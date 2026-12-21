"""Replays a real past flood into a later week (labelled SIMULATION) and runs the frozen model hour by hour.

    python -m flood_ml.replay --stations stations_training.json --readings readings.csv \
        --station BHLT0059L --event-start 2026-11-26T00:00Z --event-hours 48 \
        --insert-at 2027-01-06T00:00Z --train-to 2027-01-03T23:00Z --out output/replay
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd

from .features import NEARBY_RAIN_KM, TARGET_1H, build_features, clean_readings, km_apart
from .predict import make_forecast
from .probability import FloodChance
from .synthetic import make_scaled_storms, with_synthetic
from .train import choose_inputs, evaluate, time_split, train_model
from .weather import load_weather

LEAD_H = 1
HORIZON_H = 3
LEVEL = "danger"


def splice(raw, ids, event_start, event_hours, insert_at, lead_in_h):
    """Copies the event's readings for `ids` into the insert window."""
    raw = raw.copy()
    raw["time"] = pd.to_datetime(raw["time"], utc=True)
    lead = pd.Timedelta(hours=lead_in_h)
    span = pd.Timedelta(hours=event_hours)
    src = raw[raw["station_id"].isin(ids) & (raw["time"] >= event_start - lead) & (raw["time"] < event_start + span)]
    if src.empty:
        raise SystemExit("No readings for these stations in the event window")
    shifted = src.assign(time=src["time"] + (insert_at - event_start))
    keep = ~(raw["station_id"].isin(ids) & (raw["time"] >= insert_at - lead) & (raw["time"] < insert_at + span))
    return pd.concat([raw[keep], shifted], ignore_index=True).sort_values(["station_id", "time"])


def train_frozen(raw, stations, train_to, weather=None, blackout=None, synthetic=False):
    """Models trained only up to train_to. Readings inside blackout are left out for every station.

    With synthetic, made-up floods (synthetic.py) are added to the flood-chance training only, away from the
    blackout and the newest days used for calibration."""
    raw = raw.copy()
    raw["time"] = pd.to_datetime(raw["time"], utc=True)
    keep = raw["time"] <= train_to
    if blackout is not None:
        keep &= ~((raw["time"] >= blackout[0]) & (raw["time"] < blackout[1]))
    clean = clean_readings(raw[keep])
    feats = build_features(clean, stations, weather=weather)
    train, test, _ = time_split(feats)
    input_set, cols, _ = choose_inputs(train)
    model = train_model(train, features=cols, input_set=input_set)
    band = evaluate(model, test, stations)["band_m"]
    train1, test1, _ = time_split(feats, target=TARGET_1H, horizon_h=1)
    set1, cols1, _ = choose_inputs(train1, target=TARGET_1H, horizon_h=1)
    model1 = train_model(train1, features=cols1, input_set=set1, target=TARGET_1H, horizon_h=1)
    band1 = evaluate(model1, test1, stations, target=TARGET_1H, horizon_h=1)["band_m"]
    synth = None
    if synthetic:
        day = pd.Timedelta(hours=24)
        exclude = [(train_to - 4 * day, train_to + day)] + ([(blackout[0] - day, blackout[1] + day)] if blackout else [])
        synth = make_scaled_storms(clean, stations, exclude)
        feats = build_features(with_synthetic(clean, synth), stations, weather=weather)
    chance = FloodChance.fit(feats) or None
    chance3 = FloodChance.fit(feats, horizon_h=3) or None
    return {"model": model, "band": band, "input_set": input_set, "next_hour": (model1, band1),
            "chance": chance, "chance3": chance3, "synthetic": synth}


def _reasons(factors, key):
    up = sorted((f for f in factors if f[key] > 0), key=lambda f: -f[key])[:3]
    down = sorted((f for f in factors if f[key] < 0), key=lambda f: f[key])[:1]
    fmt = lambda fs: "; ".join(f"{f['feature']}={f['value']} ({f[key]:+.3f})" for f in fs)
    return fmt(up), fmt(down)


def hour_by_hour(frozen, scenario, stations, station_id, start, end, weather=None):
    st = next(s for s in stations if s["id"] == station_id)
    # Upstream stations and every gauge within NEARBY_RAIN_KM, so the upstream and "rain nearby" inputs are filled
    sub = [s for s in stations if s["id"] in {station_id, *st.get("upstream", [])} or (
        s.get("lat") is not None and st.get("lat") is not None and km_apart(st, s) <= NEARBY_RAIN_KM)]
    clean = clean_readings(scenario[scenario["station_id"].isin([s["id"] for s in sub])])
    actual = clean[clean["station_id"] == station_id].set_index("time")
    rows = []
    for t in pd.date_range(start, end, freq="h"):
        fc = make_forecast(frozen["model"], clean, sub, t, frozen["band"], False, weather=weather,
                           input_set=frozen["input_set"], chance_model=frozen["chance"],
                           next_hour=frozen["next_hour"], chance_model_3h=frozen.get("chance3"))
        e = next((x for x in fc["stations"] if x["station_id"] == station_id), None)
        if e is None:
            continue
        ch = e.get("flood_chance") or {}
        lv = ch.get("levels", {})
        change = e["predicted_level_m"] - e["current_level_m"]
        add_err = abs(e["base_change_m"] + sum(f["impact_m"] for f in e["factors"]) - change)
        level_for, level_against = _reasons(e["factors"], "impact_m")
        ch3 = e.get("flood_chance_3h") or {}
        lv3 = ch3.get("levels", {})
        chance_for, chance_against = _reasons(ch3.get("factors") or [], "impact_logodds")
        rows.append({
            "time": t, "level_m": e["current_level_m"],
            "rain_mm": float(actual["rainfall_mm"].get(t, np.nan)) if "rainfall_mm" in actual else np.nan,
            "pred_1h_m": (e.get("next_1h") or {}).get("predicted_level_m"),
            "pred_3h_m": e["predicted_level_m"], "low_3h_m": e["low_m"], "high_3h_m": e["high_m"],
            **{f"chance_24h_{k}": (v or {}).get("chance") for k, v in lv.items()},
            **{f"chance_3h_{k}": (v or {}).get("chance") for k, v in lv3.items()},
            **{f"already_{k}": (v or {}).get("already") for k, v in lv.items()},
            "level_reasons_for": level_for, "level_reason_against": level_against,
            "chance_reasons_for": chance_for, "chance_reason_against": chance_against,
            "additivity_error_m": round(add_err, 4),
        })
    return pd.DataFrame(rows), st


def judge(df, st, flag=0.5):
    t = pd.to_datetime(df["time"], utc=True)
    reached = t[df["level_m"] >= st[LEVEL]]
    flood_at = reached.min() if len(reached) else None
    col = f"chance_{HORIZON_H}h_{LEVEL}"
    flagged = t[(df[col].fillna(0) >= flag)] if col in df else t.iloc[:0]
    flag_at = flagged.min() if len(flagged) else None
    false_flags = 0
    for ft in flagged:  # a flag with no flood within the horizon is a false flag
        if not ((reached > ft) & (reached <= ft + pd.Timedelta(hours=HORIZON_H))).any() and not (reached <= ft).any():
            false_flags += 1
    lead_h = None if (flood_at is None or flag_at is None) else (flood_at - flag_at).total_seconds() / 3600
    return {"level": LEVEL, "level_m": st[LEVEL], "flood_at": None if flood_at is None else str(flood_at),
            "first_flag_at": None if flag_at is None else str(flag_at), "lead_hours": lead_h,
            "flag_threshold": flag, "chance_judged": col, "min_lead_hours": LEAD_H, "false_flags": false_flags,
            "passed": bool(lead_h is not None and lead_h >= LEAD_H),
            "max_additivity_error_m": float(df["additivity_error_m"].max()) if len(df) else None}


def plot(df, st, path, title="SIMULATION (scenario replay)"):
    import matplotlib.pyplot as plt
    t = pd.to_datetime(df["time"])
    fig, (a1, a2, a3) = plt.subplots(3, 1, figsize=(10, 8), sharex=True, height_ratios=[3, 1, 1.5])
    a1.plot(t, df["level_m"], color="black", label="Level (replayed)")
    a1.plot(t + pd.Timedelta(hours=3), df["pred_3h_m"], color="tab:blue", label="3 h forecast (at the hour it is for)")
    for k, c in (("normal", "green"), ("alert", "gold"), ("warning", "orange"), ("danger", "red")):
        a1.axhline(st[k], color=c, ls="--", lw=1, label=k.capitalize())
    a1.set_ylabel("m"); a1.legend(fontsize=7); a1.set_title(f"{title}: {st['name']} {st['id']}")
    a2.bar(t, df["rain_mm"].fillna(0), width=0.04, color="tab:cyan"); a2.set_ylabel("rain mm/h")
    for c, colr, lab in (("chance_3h_danger", "tab:red", "3 h chance of Danger (main alert)"),):
        if c in df:
            a3.plot(t, 100 * df[c].astype(float), color=colr, label=lab)
    a3.axhline(100 * 0.5, color="grey", ls=":"); a3.set_ylabel("%"); a3.set_ylim(0, 100); a3.legend(fontsize=7)
    fig.tight_layout(); fig.savefig(path, dpi=150); plt.close(fig)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--stations", required=True)
    p.add_argument("--readings", required=True)
    p.add_argument("--station", required=True, help="station whose past flood is replayed (and judged)")
    p.add_argument("--event-start", required=True, help="UTC start of the real event")
    p.add_argument("--event-hours", type=int, default=48)
    p.add_argument("--lead-in-hours", type=int, default=72)
    p.add_argument("--insert-at", required=True, help="UTC time the event start is moved to")
    p.add_argument("--train-to", required=True, help="UTC: the model never sees readings after this")
    p.add_argument("--flag", type=float, default=0.5)
    p.add_argument("--blackout", action="store_true",
                   help="test a real event in place: train on everything up to --train-to except the replayed "
                        "window +/- 24 h at every station (blocked hold-out); use --insert-at = --event-start")
    p.add_argument("--synthetic", action="store_true",
                   help="add made-up floods (scaled real storms) to the flood-chance training only")
    p.add_argument("--weather")
    p.add_argument("--out", default="output/replay")
    a = p.parse_args()
    stations = json.loads(Path(a.stations).read_text(encoding="utf-8"))
    raw = pd.read_csv(a.readings)
    weather = load_weather(a.weather) if a.weather else None
    ts = lambda s: pd.Timestamp(s).tz_convert("UTC") if pd.Timestamp(s).tzinfo else pd.Timestamp(s, tz="UTC")
    event_start, insert_at, train_to = ts(a.event_start), ts(a.insert_at), ts(a.train_to)
    window = (insert_at - pd.Timedelta(hours=a.lead_in_hours + 24), insert_at + pd.Timedelta(hours=a.event_hours + 24))
    if not a.blackout and window[0] + pd.Timedelta(hours=24) <= train_to:
        raise SystemExit("The replayed window must start after --train-to (the model must not see it), or use --blackout")
    st = next((s for s in stations if s["id"] == a.station), None)
    if st is None:
        raise SystemExit(f"{a.station} is not in {a.stations}")
    frozen = train_frozen(raw, stations, train_to, weather, blackout=window if a.blackout else None,
                          synthetic=a.synthetic)
    ids = [a.station, *st.get("upstream", [])]
    scenario = splice(raw, ids, event_start, a.event_hours, insert_at, a.lead_in_hours)
    df, st = hour_by_hour(frozen, scenario, stations, a.station,
                          insert_at - pd.Timedelta(hours=LEAD_H + 12), insert_at + pd.Timedelta(hours=a.event_hours), weather)
    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    df.to_csv(out / "replay.csv", index=False)
    if frozen["synthetic"] is not None:
        frozen["synthetic"].to_csv(out / "synthetic_training_floods.csv", index=False)
    result = judge(df, st, a.flag) | {"station": a.station, "event_start": str(event_start),
                                      "inserted_at": str(insert_at), "trained_to": str(train_to),
                                      "blackout": [str(w) for w in window] if a.blackout else None,
                                      "simulation": not (a.blackout and insert_at == event_start),
                                      "synthetic_training_floods": len(frozen["synthetic"].attrs.get("floods", []))
                                      if frozen["synthetic"] is not None else 0}
    (out / "summary.json").write_text(json.dumps(result, indent=2))
    try:
        plot(df, st, out / "replay.png", "SIMULATION (scenario replay)" if result["simulation"]
             else "REAL EVENT, held out of training")
    except ImportError:
        print("matplotlib not installed: no chart")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()

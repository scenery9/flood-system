"""15-minute flash flood check, separate from the hourly model.

Rule 1 (fast rise): the river rose a share X of its Normal-to-Danger gap in about 30 minutes, rain in the
last 60 minutes here or within 15 km is at least Y mm, and the river is at least halfway from Normal to Alert.
Rule 2 (Watch): rain in the last 60 minutes at a gauge within 15 km is at least Z mm.
Cut-offs are chosen on days outside the test flood windows, then frozen.

    python -m flood_ml.flash --readings ../../archive_pull/readings_dec18.csv

Sources: NWS/UCAR Flash Flood Early Warning System guide (2010), ch. 5; Liu et al. 2022 (doi:10.5194/nhess-22-361-2022)
"""
import argparse
import itertools
import json

import numpy as np
import pandas as pd

from .features import FAULT_BELOW, drop_spikes, drop_zero_glitches, km_apart
from .warnscore import score, totals

RISE_LAG = pd.Timedelta(minutes=30)
NEAR_KM = 15
GAP = pd.Timedelta(minutes=30)
MIN_LEAD_H = 0.25  # one reading ahead
X_GRID, Y_GRID, Z_GRID = (0.10, 0.15, 0.20, 0.25), (20, 30, 40), (30, 40, 50)
D_GRID, A_GRID = (2, 3, 4, 6), (20, 30, 50, 80)  # long rain: hours wet, mm in the spell
WET_MM = 0.5
WINDOW = pd.Timedelta(hours=24)
# Test floods (station, hour Danger was first seen in the hourly replay)
TEST_FLOODS = {"dengkil": ("BSPG0001L", "2026-11-24 20:00"), "jenderam": ("BSPG0003L", "2026-11-24 18:00"),
               "batu9": ("BHLT0040L", "2026-11-26 10:00"), "pekanmeru": ("BKLG0001L", "2026-12-01 12:00"),
               "kemuning": ("BKLG0040L", "2026-12-09 11:00")}


def _rain_by_station(df):
    r = df.dropna(subset=["rainfall_mm"])
    return {sid: g.set_index("time")["rainfall_mm"].sort_index() for sid, g in r.groupby("station_id")}


def rain_spell(r):
    """Hours of unbroken rain and mm so far in that spell, from JPS's 60-minute totals."""
    q = r.resample("15min").max()
    wet = q >= WET_MM
    spell = (~wet).cumsum()
    hours = wet.groupby(spell).cumsum() * 0.25
    # Each 15-min sample of a 60-min total holds a quarter of new rain
    mm = (q.where(wet, 0) / 4).groupby(spell).cumsum().where(wet, 0)
    return pd.DataFrame({"spell_h": hours, "spell_mm": mm}).reset_index()


def prepare(raw, stations):
    """One row per river reading: level, rise over about 30 min, share of gap, and rain here or within 15 km."""
    df = raw.copy()
    df["time"] = pd.to_datetime(df["time"], utc=True)
    for col in ("rainfall_mm", "river_level_m"):
        df[col] = pd.to_numeric(df[col], errors="coerce")
        df.loc[df[col] <= FAULT_BELOW, col] = float("nan")
    df = df.drop_duplicates(["station_id", "time"], keep="last")
    rain = _rain_by_station(df)
    spells = {sid: rain_spell(r) for sid, r in rain.items()}
    meta = {s["id"]: s for s in stations}
    out = []
    for sid, g in df.dropna(subset=["river_level_m"]).groupby("station_id"):
        s = meta.get(sid)
        if s is None or not all(s.get(k) is not None for k in ("normal", "alert", "danger")) or s["danger"] <= s["normal"]:
            continue
        lv = g.set_index("time")["river_level_m"].sort_index()
        lv = drop_spikes(drop_zero_glitches(lv))[0].dropna()
        if lv.empty:
            continue
        d = pd.DataFrame({"time": lv.index, "level": lv.to_numpy()})
        back = pd.DataFrame({"time": lv.index + RISE_LAG, "level_before": lv.to_numpy()})
        d = pd.merge_asof(d, back, on="time", direction="backward", tolerance=pd.Timedelta(minutes=15))
        d["rise_m"] = d["level"] - d["level_before"]
        d["rise_share"] = d["rise_m"] / (s["danger"] - s["normal"])
        near = [o for o in rain if o in meta and km_apart(s, meta[o]) <= NEAR_KM]
        d["rain_here"] = float("nan")
        for col in ("near_rain", "spell_h", "spell_mm"):
            d[col] = float("nan")
        for o in near:
            r = pd.merge_asof(d[["time"]], rain[o].rename("r").reset_index(), on="time", direction="backward",
                              tolerance=pd.Timedelta(minutes=20))["r"]
            d["near_rain"] = np.fmax(d["near_rain"].to_numpy(), r.to_numpy())
            sp = pd.merge_asof(d[["time"]], spells[o], on="time", direction="backward", tolerance=pd.Timedelta(minutes=20))
            for col in ("spell_h", "spell_mm"):
                d[col] = np.fmax(d[col].to_numpy(), sp[col].to_numpy())
            if o == sid:
                d["rain_here"] = r.to_numpy()
        d["station_id"] = sid
        d["danger"] = s["danger"]
        d["halfway"] = d["level"] >= s["normal"] + 0.5 * (s["alert"] - s["normal"])
        out.append(d)
    return pd.concat(out, ignore_index=True)


def fast_rise(d, x, y):
    return (d["rise_share"] >= x) & (d["near_rain"] >= y) & d["halfway"]


def watch(d, z):
    return d["near_rain"] >= z


def long_rain(d, hours, mm):
    """Long steady rain here or within 15 km, while the river is rising and at least halfway to Alert."""
    return (d["spell_h"] >= hours) & (d["spell_mm"] >= mm) & (d["rise_m"] > 0) & d["halfway"]


def feed_gap(last_time, now, last_was_fast_rise):
    """Readings stopped while the river was rising fast."""
    return bool(last_was_fast_rise) and now - last_time >= GAP


def windows(floods=TEST_FLOODS):
    return [(pd.Timestamp(t, tz="UTC") - WINDOW, pd.Timestamp(t, tz="UTC") + WINDOW) for _, t in floods.values()]


def outside_windows(d, floods=TEST_FLOODS):
    keep = pd.Series(True, index=d.index)
    for a, b in windows(floods):
        keep &= ~((d["time"] >= a) & (d["time"] <= b))
    return d[keep]


def score_all(d, warn):
    parts = []
    for sid, g in d.assign(w=warn).groupby("station_id"):
        g = g.sort_values("time").reset_index(drop=True)
        parts.append(score(g["time"], g["level"], g["w"], g["danger"].iloc[0], min_lead_h=MIN_LEAD_H))
    return totals(parts)


def choose(train):
    """Best CSI on Danger for each rule, ties go to the stricter cut-off."""
    best_r = max(itertools.product(X_GRID, Y_GRID), key=lambda c: ((score_all(train, fast_rise(train, *c))["CSI"] or 0), c))
    best_w = max(Z_GRID, key=lambda z: ((score_all(train, watch(train, z))["CSI"] or 0), z))
    best_l = max(itertools.product(D_GRID, A_GRID), key=lambda c: ((score_all(train, long_rain(train, *c))["CSI"] or 0), c))
    return {"x": best_r[0], "y": best_r[1], "z": best_w, "d": best_l[0], "a": best_l[1]}


def test_floods(d, cut, floods=TEST_FLOODS):
    """Per test flood: first 15-min Danger reading and the first rule flag in the 3 hours before it."""
    res = {}
    for name, (sid, t) in floods.items():
        t = pd.Timestamp(t, tz="UTC")
        g = d[(d["station_id"] == sid) & (d["time"] >= t - WINDOW) & (d["time"] <= t + WINDOW)].sort_values("time")
        over = g[g["level"] >= g["danger"]]
        if over.empty:
            res[name] = {"danger_at": None}
            continue
        onset = over["time"].min()
        before = g[(g["time"] >= onset - pd.Timedelta(hours=3)) & (g["time"] <= onset - pd.Timedelta(hours=MIN_LEAD_H))]
        row = {"danger_at": str(onset)}
        for rule, w in (("fast_rise", fast_rise(before, cut["x"], cut["y"])), ("watch", watch(before, cut["z"])),
                        ("long_rain", long_rain(before, cut["d"], cut["a"]))):
            hit = before[w.to_numpy()]
            row[rule] = None if hit.empty else {"at": str(hit["time"].min()),
                                                 "lead_min": int((onset - hit["time"].min()).total_seconds() / 60)}
        res[name] = row
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--readings", required=True)
    ap.add_argument("--stations", default="stations_training.json")
    a = ap.parse_args()
    stations = json.load(open(a.stations, encoding="utf-8"))
    d = prepare(pd.read_csv(a.readings), stations)
    train = outside_windows(d)
    cut = choose(train)
    out = {"cutoffs": cut, "rows": len(d), "train_rows": len(train),
           "train_fast_rise": score_all(train, fast_rise(train, cut["x"], cut["y"])),
           "train_watch": score_all(train, watch(train, cut["z"])),
           "train_long_rain": score_all(train, long_rain(train, cut["d"], cut["a"])),
           "test": test_floods(d, cut)}
    print(json.dumps(out, indent=1, default=str))


if __name__ == "__main__":
    main()

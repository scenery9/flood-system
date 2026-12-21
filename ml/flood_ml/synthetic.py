"""Made-up Danger floods from real storms scaled up, for TRAINING ONLY. Never score or report on them.

A real storm that lifted a river to Alert or Warning is scaled so it just passes Danger: the rise above the
pre-storm level and the rain (at the station and gauges within NEARBY_RAIN_KM) are multiplied by one factor.
Magnitude scaling: Iwana & Uchida 2021, doi:10.1371/journal.pone.0254841.
"""
import numpy as np
import pandas as pd

from .features import NEARBY_RAIN_KM, km_apart, tide_strength

MAX_SCALE = 1.5            # keeps each made-up flood close to a storm that really happened
MARGIN_M = 0.05            # scaled peak ends this far above Danger
MIN_RAIN_MM = 20.0         # rain over the 12 h before the peak, at the station or a nearby gauge
MAX_TIDE = 0.3             # tidal stations are never used
RISE_LOOKBACK_H = 12
RAIN_LOOKBACK_H = 12
FALL_BACK = 0.2            # the storm ends when the river is back to 20% of its rise
MAX_AFTER_H = 48
MAX_FLOODS = 20
MAX_PER_STATION = 2


def _overlaps(start, end, windows):
    return any(start < b and a < end for a, b in windows)


def find_donor_storms(clean, stations, exclude=()):
    """Real Alert/Warning storms that a factor of at most MAX_SCALE lifts past Danger, smallest factor first."""
    by_id = {s["id"]: s for s in stations}
    rain = clean.pivot_table(index="time", columns="station_id", values="rainfall_mm", aggfunc="sum")
    out = []
    for sid, g in clean.groupby("station_id"):
        st = by_id.get(sid)
        if not st or st.get("lat") is None or not st["danger"] > st["alert"]:
            continue
        level = g.set_index("time")["river_level_m"].sort_index()
        tide = tide_strength(level.reset_index(drop=True)).dropna()
        if tide.empty or tide.iloc[-1] >= MAX_TIDE:
            continue
        near = [o for o in rain.columns if o in by_id and by_id[o].get("lat") is not None
                and km_apart(st, by_id[o]) <= NEARBY_RAIN_KM]
        # Peaks: highest point of each run above Alert that never reached Danger
        above = (level >= st["alert"]).astype(int)
        for _, run in level[above == 1].groupby((above.diff() != 0).cumsum()[above == 1]):
            peak_t, peak = run.idxmax(), run.max()
            if peak >= st["danger"]:
                continue
            before = level[peak_t - pd.Timedelta(hours=RISE_LOOKBACK_H):peak_t]
            start_t, base = before.idxmin(), before.min()
            if not peak > base:
                continue
            factor = (st["danger"] + MARGIN_M - base) / (peak - base)
            if not 1.0 < factor <= MAX_SCALE:
                continue
            after = level[peak_t:peak_t + pd.Timedelta(hours=MAX_AFTER_H)]
            back = after[after <= base + FALL_BACK * (peak - base)]
            end_t = back.index[0] if len(back) else after.index[-1]
            rain_from = start_t - pd.Timedelta(hours=RAIN_LOOKBACK_H)
            storm_rain = rain.loc[rain_from:peak_t, near].sum().max() if near else 0.0
            if storm_rain < MIN_RAIN_MM or _overlaps(rain_from, end_t + pd.Timedelta(hours=1), exclude):
                continue
            out.append({"station_id": sid, "start": start_t, "peak": peak_t, "end": end_t, "base_m": base,
                        "factor": float(factor), "rain_from": rain_from, "gauges": near})
    return sorted(out, key=lambda d: (d["factor"], d["station_id"], d["start"]))


def scale_storm(clean, donor):
    """Rows of `clean` changed by one scaled storm, marked synthetic. `clean` is not changed."""
    f, t = donor["factor"], clean["time"]
    own = (clean["station_id"] == donor["station_id"]) & (t >= donor["start"]) & (t <= donor["end"])
    wet = clean["station_id"].isin(donor["gauges"]) & (t >= donor["rain_from"]) & (t <= donor["peak"])
    rows = clean[own | wet].copy()
    lift = own[own | wet]
    rows.loc[lift, "river_level_m"] = donor["base_m"] + (rows.loc[lift, "river_level_m"] - donor["base_m"]) * f
    rows.loc[wet[own | wet], "rainfall_mm"] *= f
    return rows.assign(synthetic=1, donor_start=donor["start"], scale=round(f, 3))


def make_scaled_storms(clean, stations, exclude=(), n=MAX_FLOODS):
    """Up to n made-up floods, at most MAX_PER_STATION per station, none overlapping. Empty frame if none."""
    picked, used, taken, floods = [], {}, [], []
    for d in find_donor_storms(clean, stations, exclude):
        touched = {d["station_id"], *d["gauges"]}
        clash = [(a, b) for a, b, ids in taken if ids & touched]  # only storms sharing a gauge can clash
        if used.get(d["station_id"], 0) >= MAX_PER_STATION or _overlaps(d["rain_from"], d["end"], clash):
            continue
        picked.append(scale_storm(clean, d))
        floods.append({k: d[k] for k in ("station_id", "start", "peak", "factor")})
        used[d["station_id"]] = used.get(d["station_id"], 0) + 1
        taken.append((d["rain_from"], d["end"] + pd.Timedelta(hours=1), touched))
        if len(picked) >= n:
            break
    cols = ["station_id", "time", "rainfall_mm", "river_level_m", "synthetic", "donor_start", "scale"]
    out = pd.concat(picked, ignore_index=True)[cols] if picked else pd.DataFrame(columns=cols)
    out.attrs["floods"] = floods
    return out


def with_synthetic(clean, synth):
    """A copy of `clean` where the synthetic rows replace the real rows at the same station and hour."""
    if synth.empty:
        return clean.copy()
    key = ["station_id", "time"]
    real = clean.merge(synth[key].assign(_s=1), on=key, how="left")
    kept = real[real["_s"].isna()].drop(columns="_s")
    return pd.concat([kept, synth[clean.columns]], ignore_index=True).sort_values(key, ignore_index=True)

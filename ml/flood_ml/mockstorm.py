"""Mock flood storms for TRAINING ONLY: rain first, then the river rises past Danger. Never score or report on them.

Default mode "shape": with realistic rain the fitted response almost never reached Danger (22 Dec 2026), so the
real response curve (lag, drain time) is stretched to reach Danger. The rain-to-rise size is our rule, not physics.
Storms go into virtual copies of each station (own timeline, no location), so real stations are never changed.

Each station's rain-to-river response is a linear reservoir (Nash 1957) fitted on its own real storms:
rise_t = rise_{t-1} * exp(-dt/T) + k * rain_{t-lag}. The mock rain is then set just high enough to pass Danger,
within standard rain bands and never above the largest real storm. Virtual floods from rainfall-runoff theory
for ML training: Hitokoto & Araki 2024, doi:10.64697/HIC2024_P724.
"""
import zlib

import numpy as np
import pandas as pd
from scipy.signal import lfilter

from .features import NEARBY_RAIN_KM, km_apart, tide_strength
from .synthetic import MARGIN_M, MAX_TIDE, _overlaps

STEP = pd.Timedelta(minutes=15)
STEPS_H = 4
LAGS = (0, 1, 2, 3, 4, 6, 8, 12, 16, 24)          # in 15-minute steps
DRAIN_H = (1, 2, 3, 6, 12, 24, 48)
STORM_RAIN_3H_MM = 10.0
FIT_BEFORE, FIT_AFTER = 3 * STEPS_H, 36 * STEPS_H
MIN_STORMS = 2
MIN_FIT_R2 = 0.3
BANDS = {"medium": (2.5, 10.0), "heavy": (10.0, 50.0)}  # mm per hour (WMO intensity classes)
DURATIONS_H = (3, 6, 12)
FAST_MIN_MM, FAST_MAX_LAG = 30.0, 2                 # 1-hour burst, lag of 30 minutes or less
FAST_CROSS_MIN = 60
DRY_H, GAP_H, MAX_AFTER_H = 24, 12, 24
COPIES = 10                 # virtual copies per fitted station, each its own timeline
MAX_PER_COPY = 20


def _grid(raw):
    """15-minute level and rain per station from raw readings."""
    out = {}
    for sid, g in raw.groupby("station_id"):
        g = g.set_index("time").sort_index()
        level = g["river_level_m"].resample(STEP).last().ffill(limit=16)
        rain = g["rainfall_mm"].resample(STEP).sum(min_count=1)
        out[sid] = (level, rain if g["rainfall_mm"].notna().any() else None)
    return out


def _reservoir(rain, lag, drain_h):
    x = np.concatenate([np.zeros(lag), rain[:len(rain) - lag]]) if lag else rain
    return lfilter([1.0], [1.0, -np.exp(-1.0 / (drain_h * STEPS_H))], x)


def fit_response(level, rain):
    """(k m/mm, drain_h, lag_steps, r2, storms) from real storms, or None."""
    lv, rn = level.to_numpy(float), rain.reindex(level.index).fillna(0).to_numpy(float)
    r3 = pd.Series(rn).rolling(12, min_periods=1).sum().to_numpy()
    starts = np.flatnonzero((r3 >= STORM_RAIN_3H_MM) & (np.roll(r3, 1) < STORM_RAIN_3H_MM))
    wins, last = [], -10 ** 9
    for i in starts:
        a, b = i - 12 - FIT_BEFORE, i + FIT_AFTER
        if a < 0 or b > len(lv) or i - last < FIT_AFTER or np.isnan(lv[a]) or np.isnan(lv[a:b]).mean() > 0.25:
            continue
        wins.append((rn[a:b], lv[a:b] - lv[a]))
        last = i
    if len(wins) < MIN_STORMS:
        return None
    best = None
    for lag in LAGS:
        for d in DRAIN_H:
            x = np.concatenate([_reservoir(r, lag, d) for r, _ in wins])
            y = np.concatenate([w for _, w in wins])
            ok = ~np.isnan(y)
            sxx = float(x[ok] @ x[ok])
            if sxx <= 0:
                continue
            k = float(x[ok] @ y[ok]) / sxx
            sse = float(((y[ok] - k * x[ok]) ** 2).sum())
            if k > 0 and (best is None or sse < best[0]):
                sst = float(((y[ok] - y[ok].mean()) ** 2).sum())
                best = (sse, k, d, lag, 1 - sse / sst if sst > 0 else 0.0)
    if best is None or best[4] < MIN_FIT_R2:
        return None
    return {"k": best[1], "drain_h": best[2], "lag_steps": best[3], "r2": round(best[4], 3), "storms": len(wins)}


def _shape(n):
    w = np.minimum(np.arange(1, n + 1), np.arange(n, 0, -1)).astype(float)  # rise and fall
    return w / w.sum()


def design(resp, need_m, cap_mm, kind, band=None, hours=None, mode="shape"):
    """15-minute rain and river rise for one mock storm, or None.

    "physics": rain is raised until the fitted response passes Danger (skipped if beyond the band or cap).
    "shape": rain sits in the middle of its band, and the response curve (real lag and drain) is stretched to Danger."""
    n = (1 if kind == "fast" else hours) * STEPS_H
    shape = _shape(n)
    tail = MAX_AFTER_H * STEPS_H
    unit = _reservoir(np.concatenate([shape, np.zeros(tail)]), resp["lag_steps"], resp["drain_h"]) * resp["k"]
    if mode == "shape":
        total = min(cap_mm, FAST_MIN_MM if kind == "fast" else sum(BANDS[band]) / 2 * hours)
        rise = unit / unit.max() * need_m
    else:
        total = need_m / unit.max()
        if kind == "fast":
            total = max(total, FAST_MIN_MM)
        else:
            lo, hi = BANDS[band]
            if total / hours > hi:
                return None
            total = max(total, lo * hours)
        if total > cap_mm:
            return None
        rise = unit * total
    cross = int(np.argmax(rise >= need_m - MARGIN_M))
    if kind == "fast" and cross * 15 > FAST_CROSS_MIN:
        return None
    end = cross + int(np.argmax(rise[cross:] < 0.1 * rise.max())) if (rise[cross:] < 0.1 * rise.max()).any() else len(rise)
    return {"rain": np.concatenate([shape * total, np.zeros(len(rise) - n)])[:end], "rise": rise[:end],
            "total_mm": round(float(total), 1), "cross_min": cross * 15}


def _label(kind, band, hours):
    return f"{kind} {band} {hours}h" if band else f"{kind} {hours}h"


def make_mock_copies(raw, clean, stations, before, copies=COPIES, n=MAX_PER_COPY):
    """Virtual copies of each fitted station (id `SID~mN`, no location, so real stations never see their rain),
    each a copy of the real timeline before `before` with mock storms in its quiet spells.

    Returns (15-minute readings of the copies, copy station entries, summary)."""
    raw = raw.copy()
    raw["time"] = pd.to_datetime(raw["time"], utc=True)
    by_id = {s["id"]: s for s in stations}
    grid = _grid(raw[raw["time"] < before])
    rains = {sid: r for sid, (_, r) in grid.items() if r is not None}
    cap = max(float(r.fillna(0).rolling(48, min_periods=1).sum().max()) for r in rains.values())
    combos = [("fast", None, 1)] + [("slow", b, h) for b in BANDS for h in DURATIONS_H]
    hourly = {sid: g.set_index("time") for sid, g in clean[clean["time"] < before].groupby("station_id")}
    rows, metas, storms, fits = [], [], [], {}
    for sid, (level, own) in grid.items():
        st = by_id.get(sid)
        if not st or st.get("lat") is None or not st["danger"] > st["alert"] or sid not in hourly:
            continue
        tide = tide_strength(hourly[sid]["river_level_m"].reset_index(drop=True)).dropna()
        if tide.empty or tide.iloc[-1] >= MAX_TIDE:
            continue
        gauges = sorted((o for o in rains if by_id.get(o, {}).get("lat") is not None
                         and km_apart(st, by_id[o]) <= NEARBY_RAIN_KM), key=lambda o: km_apart(st, by_id[o]))
        if not gauges:
            continue
        resp = fit_response(level, pd.concat([rains[o] for o in gauges], axis=1).max(axis=1))
        if resp is None:
            continue
        fits[sid] = resp
        # The copy's own rain gauge: the station's, else the nearest one
        rain = (own if own is not None else rains[gauges[0]]).reindex(level.index).fillna(0.0)
        r24 = rain.resample("1h").sum().rolling(DRY_H, min_periods=1).sum()
        h = hourly[sid]["river_level_m"]
        quiet = h.index[(h < st["alert"]).to_numpy() & (r24.reindex(h.index).fillna(0) < 1.0).to_numpy()]
        for c in range(copies):
            cid = f"{sid}~m{c}"
            lv, rn = level.copy(), rain.copy()
            rng = np.random.default_rng(zlib.crc32(cid.encode()))
            taken, made = [], 0
            for t0 in quiet[rng.permutation(len(quiet))]:
                if made >= n:
                    break
                if pd.isna(lv.get(t0)):
                    continue
                kind, band, hours = combos[rng.integers(len(combos))]
                if kind == "fast" and resp["lag_steps"] > FAST_MAX_LAG:
                    kind, band, hours = combos[1 + rng.integers(len(combos) - 1)]
                base = float(lv[t0])
                s = design(resp, st["danger"] + MARGIN_M - base, cap, kind, band, hours)
                if s is None:
                    continue
                t1 = t0 + STEP * (len(s["rise"]) - 1)
                pad = pd.Timedelta(hours=GAP_H)
                if t1 >= before or _overlaps(t0 - pad, t1 + pad, taken):
                    continue
                idx = pd.date_range(t0, t1, freq=STEP)
                lv.loc[idx], rn.loc[idx] = base + s["rise"], s["rain"]
                taken.append((t0 - pad, t1 + pad))
                storms.append({"station_id": sid, "copy": cid, "start": str(t0), "end": str(t1), "kind": kind,
                               "band": band, "hours": hours, "total_mm": s["total_mm"],
                               "cross_after_min": s["cross_min"], "base_m": round(base, 2)})
                made += 1
            rows.append(pd.DataFrame({"station_id": cid, "time": lv.index, "rainfall_mm": rn.to_numpy(),
                                      "river_level_m": lv.to_numpy()}))
            metas.append({**st, "id": cid, "lat": None, "lon": None, "mock_of": sid})
    copy_raw = pd.concat(rows, ignore_index=True) if rows else pd.DataFrame(
        columns=["station_id", "time", "rainfall_mm", "river_level_m"])
    summary = {"mode": "shape", "rain_cap_mm": round(cap, 1), "stations_fitted": len(fits), "copies_per_station": copies,
               "storms": len(storms),
               "by_kind": pd.Series([_label(s["kind"], s["band"], s["hours"]) for s in storms]).value_counts().to_dict()
               if storms else {},
               "fits": {k: {**v, "k": round(v["k"], 4)} for k, v in fits.items()}, "storm_list": storms}
    return copy_raw, metas, summary


def storm_rows(feats, storms, lead_h=0):
    """Rows of the copies from each mock storm's first rain to its end. Earlier rows would label calm, dry hours as floods."""
    keep = pd.Series(False, index=feats.index)
    for s in storms:
        a, b = pd.Timestamp(s["start"]) - pd.Timedelta(hours=lead_h), pd.Timestamp(s["end"])
        keep |= (feats["station_id"] == s["copy"]) & (feats["time"] >= a) & (feats["time"] <= b)
    return feats[keep]


def plot_example(raw_mock, storm, station, path):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    t0 = pd.Timestamp(storm["start"])
    g = raw_mock[(raw_mock["station_id"] == storm["copy"]) & (raw_mock["time"] >= t0 - pd.Timedelta(hours=6))
                 & (raw_mock["time"] <= t0 + pd.Timedelta(hours=30))].sort_values("time")
    fig, ax = plt.subplots(figsize=(8, 4))
    ax.plot(g["time"], g["river_level_m"], color="tab:blue", label="river level (mock)")
    for name, c in (("alert", "gold"), ("warning", "orange"), ("danger", "red")):
        ax.axhline(station[name], color=c, ls="--", lw=1, label=name.title())
    ax.set_ylabel("level (m)")
    a2 = ax.twinx()
    a2.bar(g["time"], g["rainfall_mm"].fillna(0), width=0.008, color="tab:cyan", alpha=0.6)
    a2.set_ylabel("rain (mm per 15 min)")
    ax.set_title(f"MOCK storm at {station['name']} ({storm['kind']}, {storm['band'] or 'burst'}, "
                 f"{storm['hours']} h, {storm['total_mm']} mm)")
    ax.legend(loc="upper left", fontsize=8)
    fig.autofmt_xdate()
    fig.tight_layout()
    fig.savefig(path, dpi=130)
    plt.close(fig)

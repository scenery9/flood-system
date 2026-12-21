"""Cleaning and feature building. Each feature at time t uses only readings at or before t."""
import numpy as np
import pandas as pd

from .weather import FILL_INTERACTION, FORECAST_FEATURES, weather_features

HORIZON_H = 3
OWN_FEATURES = [
    "level_above_normal",
    "level_change_1h",
    "level_change_2h",
    "level_change_3h",
    "same_time_12h_ago",
    "same_time_25h_ago",
    "rain_sum_1h",
    "rain_sum_3h",
    "rain_sum_6h",
    "rain_sum_24h",
    "rain_sum_72h",  # rain over the last 3 days: how wet the ground already is
]
# Mean of the station's upstream stations, NaN when there are none
UPSTREAM_FEATURES = [
    "up_level_change_1h",
    "up_level_change_3h",
    "up_rain_sum_3h",
    "up_rain_sum_6h",
]
BASE_FEATURES = OWN_FEATURES + UPSTREAM_FEATURES
API_DECAY_PER_DAY = 0.85  # antecedent precipitation index decay per day
API_DAYS = 7
HISTORY_FEATURES = [
    "wet_hours_24h",
    "consecutive_wet_hours",
    "wet_days_3d",            # days with >= 1 mm in the last 3 (ETCCDI wet day)
    "api_7d",
]
# Forecast inputs are NaN when no forecast was logged, which tree models handle
FEATURES = BASE_FEATURES + HISTORY_FEATURES + FORECAST_FEATURES + [FILL_INTERACTION]
# Shares of the Normal-to-Danger gap, so stations with different datums compare.
# flashiness is the Richards-Baker index (Baker et al. 2004) on hourly level.
JUMPINESS_FEATURES = ["rain_response", "flashiness"]
HEAVY_RAIN_3H_MM = 10.0
MIN_HEAVY_RAIN_HOURS = 6  # about two storms, so one storm alone does not decide it
MIN_FLASHINESS_HOURS = 72
# Rain at other gauges within this distance (Qiao et al. 2024), so a storm is seen before it reaches the river's gauge
NEARBY_RAIN_KM = 15.0
NEARBY_FEATURES = ["near_rain_mean_3h", "near_rain_max_1h", "near_rain_max_3h"]
# Share of level swings that follow the tide, from a cut-down harmonic fit (Pawlowicz et al. 2002, T_TIDE)
TIDE = "tide_strength"
TIDE_PERIODS_H = (12.42, 23.93)  # M2 (twice-daily) and K1 (daily) tides
TIDE_WINDOW_H = 336               # 14 days
TIDE_MIN_HOURS = 72
TIDE_EVERY_H = 24
# Tide-timing inputs only where the river follows the tide, so rain-fed rivers do not borrow tidal-gate patterns
TIDAL_MIN = 0.3
# Typical rise from just before heavy rain to the peak, as a share of Normal-to-Danger (a hydrologic signature,
# McMillan 2020). Urban rivers rise about 1.5x more (development-log.md, 20 Dec 2026).
STORM_RISE = "storm_rise"
STORM_RAIN_3H_MM = 20.0
STORM_PEAK_WINDOW_H = 12
MIN_STORMS = 2
TIDE_GATES_CYCLE = False  # on for every model hurt the level forecast (19 Dec 2026), see probability.py
# Level change every 3 h back to 24 or 36 h (Panthi et al. 2026)
LEVEL_HISTORY_HOURS = range(6, 37, 3)
LEVEL_HISTORY_36H = [f"level_change_{h}h" for h in LEVEL_HISTORY_HOURS]
LEVEL_HISTORY_24H = [c for h, c in zip(LEVEL_HISTORY_HOURS, LEVEL_HISTORY_36H) if h <= 24]
# Not inputs. Used for the interaction input and to find high-water hours.
FILL, SPAN = "fill_to_alert", "alert_span_m"
LEVEL_SPANS = {"alert": SPAN, "warning": "warning_span_m", "danger": "danger_span_m"}
# Change over the 3 h after the same moment 12 h and 25 h ago, which carries each station's tide timing
CYCLE_INPUTS = {"same_time_12h_ago": 12, "same_time_25h_ago": 25}
TARGET = "target_change_m"
TARGET_1H = "target_change_1h_m"
# Highest level in the next 3, 24 or 72 h minus the level now
PEAK_HORIZONS_H = (3, 24, 72)
PEAK_TARGETS = {h: f"target_peak_rise_{h}h" for h in PEAK_HORIZONS_H}
PEAK_MIN_COVERAGE = 0.75
LINEAR_TREND = "linear_trend_change_m"  # baseline only, never a model input
FAULT_BELOW = -8888  # JPS codes: -9999 offline, -8888 estimated
# An isolated 0.00 far from its neighbours is a feed glitch. Same rule as logger collect.py.
ZERO_JUMP_M = 0.3
ZERO_NEIGHBOUR_H = 2
# V-shaped spike to 0.00 with both neighbours on the same side of 0
ZERO_SPIKE_M = 0.1
ZERO_SPIKE_WINDOW = pd.Timedelta(minutes=30)
# Isolated spikes (QARTOD spike test). FAIL is removed from training, SUSPECT is only counted.
SPIKE_FAIL_M = 0.5
SPIKE_SUSPECT_M = 0.3
SPIKE_RETURN = 0.2
SPIKE_WINDOW = pd.Timedelta(minutes=30)

# Straight-line baseline from the FloodWatch app. Slower changes count as "no change".
TREND_MIN_RATE_M_PER_H = 0.02
TREND_POINTS = 4


def validate_stations(stations):
    ids = [s["id"] for s in stations]
    if len(ids) != len(set(ids)):
        raise ValueError("stations.json: a station id is listed twice")
    for s in stations:
        if not s["normal"] <= s["alert"] <= s["warning"] <= s["danger"]:
            raise ValueError(f"stations.json: thresholds of {s['id']} are not in order")
        up = s.get("upstream", [])
        if s["id"] in up:
            raise ValueError(f"stations.json: {s['id']} lists itself as upstream")
        unknown = [u for u in up if u not in ids]
        if unknown:
            raise ValueError(f"stations.json: upstream of {s['id']} not in the file: {unknown}")


def drop_zero_glitches(level):
    """Marks a 0.00 as missing when it jumps away from both neighbours, or is a spike."""
    level = level.copy()
    valid = level.dropna()
    if not (valid == 0).any():
        return level
    near = pd.Timedelta(hours=ZERO_NEIGHBOUR_H)
    times, values = valid.index, valid.to_numpy()
    for i in np.flatnonzero(values == 0):
        sides = []
        if i > 0 and times[i] - times[i - 1] <= near:
            sides.append(values[i - 1])
        if i + 1 < len(values) and times[i + 1] - times[i] <= near:
            sides.append(values[i + 1])
        jump = bool(sides) and all(abs(v) > ZERO_JUMP_M for v in sides)
        spike = (0 < i < len(values) - 1
                 and times[i] - times[i - 1] <= ZERO_SPIKE_WINDOW and times[i + 1] - times[i] <= ZERO_SPIKE_WINDOW
                 and np.sign(values[i - 1]) == np.sign(values[i + 1])
                 and min(abs(values[i - 1]), abs(values[i + 1])) >= ZERO_SPIKE_M)
        if jump or spike:
            level.loc[times[i]] = np.nan
    return level


def spike_size(level):
    """Size of each reading's isolated spike in metres, 0 when it is not one."""
    size = pd.Series(0.0, index=level.index)
    valid = level.dropna()
    if len(valid) < 3:
        return size
    t, x = valid.index, valid.to_numpy(float)
    jump_in, jump_out = x[1:-1] - x[:-2], x[2:] - x[1:-1]
    smaller = np.minimum(np.abs(jump_in), np.abs(jump_out))
    is_spike = ((np.sign(jump_in) * np.sign(jump_out) < 0)
                & (np.abs(x[2:] - x[:-2]) <= SPIKE_RETURN * smaller)
                & (t[1:-1] - t[:-2] <= SPIKE_WINDOW) & (t[2:] - t[1:-1] <= SPIKE_WINDOW))
    size.loc[t[1:-1]] = np.where(is_spike, smaller, 0.0)
    return size


def drop_spikes(level):
    """Returns (level without spikes >= SPIKE_FAIL_M, removed count, suspect count)."""
    size = spike_size(level)
    fail = size >= SPIKE_FAIL_M
    suspect = (size >= SPIKE_SUSPECT_M) & ~fail
    return level.mask(fail), int(fail.sum()), int(suspect.sum())


def clean_readings(raw):
    """Hourly rows per station with glitches removed and gaps up to 2 h filled. `raw` is not changed."""
    df = raw.copy()
    df["time"] = pd.to_datetime(df["time"], utc=True)
    for col in ("rainfall_mm", "river_level_m"):
        df[col] = pd.to_numeric(df[col], errors="coerce")
        df.loc[df[col] <= FAULT_BELOW, col] = np.nan
    df.loc[df["rainfall_mm"] < 0, "rainfall_mm"] = np.nan
    out, removed, suspect = [], {}, {}
    for sid, g in df.groupby("station_id"):
        g = g.drop_duplicates("time", keep="last").set_index("time").sort_index()
        g["river_level_m"] = drop_zero_glitches(g["river_level_m"])
        g["river_level_m"], n_fail, n_suspect = drop_spikes(g["river_level_m"])
        if n_fail:
            removed[sid] = n_fail
        if n_suspect:
            suspect[sid] = n_suspect
        hourly = pd.DataFrame({
            "rainfall_mm": g["rainfall_mm"].resample("1h").sum(min_count=1),
            "river_level_m": g["river_level_m"].resample("1h").last(),
        })
        hourly["river_level_m"] = hourly["river_level_m"].interpolate(limit=2, limit_area="inside")
        hourly["station_id"] = sid
        out.append(hourly.reset_index())
    cols = ["station_id", "time", "rainfall_mm", "river_level_m"]
    clean = pd.concat(out, ignore_index=True)[cols] if out else pd.DataFrame(columns=cols)
    clean.attrs["spikes"] = {"removed": sum(removed.values()), "suspect_kept": sum(suspect.values()),
                             "removed_by_station": removed, "suspect_by_station": suspect,
                             "fail_m": SPIKE_FAIL_M, "suspect_m": SPIKE_SUSPECT_M}
    return clean


def _own_series(g):
    level, rain = g["river_level_m"], g["rainfall_mm"]
    s = pd.DataFrame({"time": g["time"]})
    s["level_change_1h"] = level - level.shift(1)
    s["level_change_2h"] = level - level.shift(2)
    s["level_change_3h"] = level - level.shift(3)
    for h, col in zip(LEVEL_HISTORY_HOURS, LEVEL_HISTORY_36H):
        s[col] = level - level.shift(h)
    s["rain_sum_1h"] = rain
    for h in (3, 6, 24, 72):
        s[f"rain_sum_{h}h"] = rain.rolling(h, min_periods=h).sum()
    for col, values in rain_history(rain).items():
        s[col] = values
    return s


def rain_history(rain):
    rain = rain.astype(float)
    known = rain.notna()
    wet = (rain > 0).astype(float).where(known)
    out = {"wet_hours_24h": wet.rolling(24, min_periods=24).sum()}
    run = (rain > 0).astype(int).to_numpy()
    length = np.zeros(len(run))
    for i, w in enumerate(run):
        length[i] = length[i - 1] + 1 if w and i > 0 else float(w)
    out["consecutive_wet_hours"] = pd.Series(length, index=rain.index).where(known)
    day = rain.rolling(24, min_periods=24).sum()
    windows = pd.concat([day, day.shift(24), day.shift(48)], axis=1)
    out["wet_days_3d"] = (windows >= 1.0).sum(axis=1).where(windows.notna().all(axis=1))
    # Sum of rain over 7 days, weighted by decay^(age in days)
    hours = API_DAYS * 24
    weights = API_DECAY_PER_DAY ** (np.arange(hours) / 24.0)
    filled = rain.fillna(0.0).to_numpy()
    api = np.convolve(filled, weights)[:len(filled)]
    seen = known.astype(float).rolling(hours, min_periods=1).sum().to_numpy()
    out["api_7d"] = pd.Series(np.where(seen >= 0.75 * hours, api, np.nan), index=rain.index)
    return out


def jumpiness(level, rain_3h, span):
    """Only readings at or before each hour are used. Empty when span <= 0."""
    if not span > 0:
        nan = pd.Series(np.nan, index=level.index)
        return {"rain_response": nan, "flashiness": nan}
    rise_after = (level.shift(-3) - level).where(rain_3h >= HEAVY_RAIN_3H_MM)
    known = rise_after.shift(3)
    step = (level - level.shift(1)).abs()
    return {"rain_response": known.expanding(min_periods=MIN_HEAVY_RAIN_HOURS).median() / span,
            "flashiness": step.expanding(min_periods=MIN_FLASHINESS_HOURS).mean() / span}


def tide_strength(level):
    """R2 of tide waves on the past 14 days of level (after a straight line), updated daily. NaN before 72 h."""
    y_all = level.to_numpy(float)
    t_all = np.arange(len(y_all), dtype=float)
    out = np.full(len(y_all), np.nan)
    for i in range(TIDE_MIN_HOURS - 1, len(y_all), TIDE_EVERY_H):
        lo = max(0, i + 1 - TIDE_WINDOW_H)
        y, t = y_all[lo:i + 1], t_all[lo:i + 1]
        ok = ~np.isnan(y)
        if ok.sum() < TIDE_MIN_HOURS:
            continue
        y, t = y[ok], t[ok]
        trend = np.column_stack([np.ones_like(t), t])
        waves = [f(2 * np.pi * t / p) for p in TIDE_PERIODS_H for f in (np.cos, np.sin)]
        r_trend = y - trend @ np.linalg.lstsq(trend, y, rcond=None)[0]
        full = np.column_stack([trend, *waves])
        r_full = y - full @ np.linalg.lstsq(full, y, rcond=None)[0]
        var = float(r_trend @ r_trend)
        out[i] = 0.0 if var <= 1e-12 else 1.0 - float(r_full @ r_full) / var
    return pd.Series(out, index=level.index).ffill()


def storm_rise(level, rain_3h, span):
    """Median past storm rise / span. A storm counts only once its 12 h peak window has passed. NaN before 2 storms."""
    out = pd.Series(np.nan, index=level.index)
    if not span > 0:
        return out
    lv, r3 = level.to_numpy(float), rain_3h.to_numpy(float)
    starts = np.flatnonzero((r3 >= STORM_RAIN_3H_MM) & ~(np.roll(r3, 1) >= STORM_RAIN_3H_MM))
    known = pd.Series(np.nan, index=level.index)
    for i in starts:
        end = i + STORM_PEAK_WINDOW_H
        if i < 3 or end >= len(lv) or np.isnan(lv[i - 3]):
            continue
        peak = np.nanmax(lv[i - 2:end + 1]) if np.isfinite(lv[i - 2:end + 1]).any() else np.nan
        known.iloc[end] = (peak - lv[i - 3]) / span
    return known.expanding(min_periods=MIN_STORMS).median().where(known.notna().cumsum() >= MIN_STORMS).ffill()


def km_apart(a, b):
    """Flat-earth distance, close enough below 50 km."""
    dx = (a["lon"] - b["lon"]) * np.cos(np.radians(a["lat"]))
    return 111.2 * float(np.hypot(a["lat"] - b["lat"], dx))


def nearby_rain(series, by_id, sid):
    """Mean and max rain at other gauges within NEARBY_RAIN_KM. Empty dict when there are none."""
    me = by_id[sid]
    if me.get("lat") is None or me.get("lon") is None:
        return {}
    near = [series[o] for o in series if o != sid and by_id.get(o, {}).get("lat") is not None
            and by_id[o].get("lon") is not None and km_apart(me, by_id[o]) <= NEARBY_RAIN_KM]
    if not near:
        return {}
    r1 = pd.concat([s["rain_sum_1h"] for s in near], axis=1)
    r3 = pd.concat([s["rain_sum_3h"] for s in near], axis=1)
    return {"near_rain_mean_3h": r3.mean(axis=1), "near_rain_max_1h": r1.max(axis=1),
            "near_rain_max_3h": r3.max(axis=1)}


def _linear_trend(level):
    """Change over HORIZON_H hours if the least-squares line through the last 4 hours continues."""
    slope = (-1.5 * level.shift(3) - 0.5 * level.shift(2) + 0.5 * level.shift(1) + 1.5 * level) / 5.0
    change = slope * HORIZON_H
    return change.where(slope.abs() >= TREND_MIN_RATE_M_PER_H, 0.0).where(slope.notna())


def peak_rise(level, hours):
    """Highest level in the next `hours` hours minus the level now."""
    ahead = level[::-1].rolling(hours, min_periods=int(np.ceil(hours * PEAK_MIN_COVERAGE))).max()[::-1].shift(-1)
    return ahead - level


def build_features(clean, stations, with_target=True, weather=None):
    by_id = {s["id"]: s for s in stations}
    series = {}
    for sid, g in clean.groupby("station_id"):
        series[sid] = _own_series(g.sort_values("time")).set_index("time")
    out = []
    for sid, g in clean.groupby("station_id"):
        if sid not in by_id:
            continue
        g = g.sort_values("time").copy()
        level = g["river_level_m"]
        g["level_above_normal"] = level - by_id[sid]["normal"]
        g[SPAN] = by_id[sid]["alert"] - by_id[sid]["normal"]
        g[FILL] = g["level_above_normal"] / g[SPAN] if g[SPAN].iloc[0] > 0 else np.nan
        for name in ("warning", "danger"):
            g[LEVEL_SPANS[name]] = by_id[sid][name] - by_id[sid]["normal"]
        own = series[sid]
        for col in own.columns:
            g[col] = own[col].to_numpy()
        for col, h in CYCLE_INPUTS.items():
            g[col] = level.shift(h - HORIZON_H) - level.shift(h)
        g[TIDE] = tide_strength(level).to_numpy()
        g[STORM_RISE] = storm_rise(level, g["rain_sum_3h"], g[LEVEL_SPANS["danger"]].iloc[0]).to_numpy()
        if TIDE_GATES_CYCLE:
            for col in CYCLE_INPUTS:
                g[col] = g[col].where(g[TIDE] >= TIDAL_MIN)
        for col, values in jumpiness(level, g["rain_sum_3h"], g[LEVEL_SPANS["danger"]].iloc[0]).items():
            g[col] = values
        ups = [series[u] for u in by_id[sid].get("upstream", []) if u in series]
        pairs = (("up_level_change_1h", "level_change_1h"), ("up_level_change_3h", "level_change_3h"),
                 ("up_rain_sum_3h", "rain_sum_3h"), ("up_rain_sum_6h", "rain_sum_6h"))
        for up_col, src in pairs:
            if ups:
                avg = pd.concat([u[src] for u in ups], axis=1).mean(axis=1, skipna=True)
                g[up_col] = avg.reindex(g["time"]).to_numpy()
            else:
                g[up_col] = np.nan
        near = nearby_rain(series, by_id, sid)
        for col in NEARBY_FEATURES:
            g[col] = near[col].reindex(g["time"]).to_numpy() if near else np.nan
        g[LINEAR_TREND] = _linear_trend(level)
        if with_target:
            g[TARGET] = level.shift(-HORIZON_H) - level
            g[TARGET_1H] = level.shift(-1) - level
            for h, col in PEAK_TARGETS.items():
                g[col] = peak_rise(level, h)
        out.append(g)
    if not out:
        extra = [*LEVEL_HISTORY_36H, *JUMPINESS_FEATURES, *NEARBY_FEATURES, TIDE, STORM_RISE, LINEAR_TREND, FILL, *LEVEL_SPANS.values()] + (
            [TARGET, TARGET_1H, *PEAK_TARGETS.values()] if with_target else [])
        return pd.DataFrame(columns=list(clean.columns) + FEATURES + extra)
    feats = pd.concat(out, ignore_index=True)
    wf = weather_features(feats[["station_id", "time"]], weather)
    for col in FORECAST_FEATURES:
        feats[col] = wf[col].to_numpy()
    # Forecast rain weighted by how full the river already is
    feats[FILL_INTERACTION] = feats["fc_rain_day1_mm"] * feats[FILL].clip(lower=0, upper=1.5)
    return feats


def risk_level(level, st):
    if level >= st["danger"]:
        return 3
    if level >= st["warning"]:
        return 2
    if level >= st["alert"]:
        return 1
    return 0

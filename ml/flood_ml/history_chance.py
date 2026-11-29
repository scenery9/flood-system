"""Flood chance from the logged JPS history: how often a river actually reached Alert,
Warning or Danger within the next 24 hours, from a similar place and trend.

For the app, until the trained flood-chance model (probability.py) is published live:
it needs only the river level now, the change over the last 3 hours and the station's
JPS levels, so it works for every station that has JPS levels, even ones not trained on.

Cells: for each level L the river is below now,
  fill   (level - Normal) / (L - Normal), in bands FILL_EDGES (how far up to L it is)
  trend  rising (> +TREND_M in 3 h), falling (< -TREND_M), else steady
  n, k   hours in that cell with 24 h ahead read (features.PEAK_MIN_COVERAGE), and how many
         of them reached L. chance = k / n, with its Wilson 95% interval.
Each station gets its own cells (a tidal river near the sea reaches Danger at high tide
from below Normal; a hill river does not), and the app uses, in order: the station's
band and trend, the station's band, all stations' band and trend, all stations' band,
taking the first with at least MIN_HOURS hours; none: no chance shown.
Stations with a jump above GLITCH_JUMP_M in one hour are left out (a sensor fault, not
a river; plot_predictions.py uses the same rule). Neighbouring hours of one river are not
independent, so n overstates the evidence: the interval is a floor on the uncertainty.

    python -m flood_ml.history_chance --stations stations_training.json --readings readings.csv \
        --out ../app/assets/flood_history.json
"""
import argparse
import json
import math
from pathlib import Path

import numpy as np
import pandas as pd

from .features import LEVEL_SPANS, PEAK_TARGETS, build_features, clean_readings
from .plot_predictions import GLITCH_JUMP_M

LEVELS = ("alert", "warning", "danger")
FILL_EDGES = (0.0, 0.25, 0.5, 0.75, 1.0)  # bands: below Normal, 0-25%, 25-50%, 50-75%, 75-100% of the way
TRENDS = ("falling", "steady", "rising")
TREND_M = 0.05
MIN_HOURS = 30
PEAK = PEAK_TARGETS[24]


def fill_band(fill):
    """0 = below Normal, 1..4 = the quarter of the way up to the level."""
    return int(np.searchsorted(FILL_EDGES, fill, side="right")) if fill < 1 else None


def trend_of(change_3h):
    return "rising" if change_3h > TREND_M else "falling" if change_3h < -TREND_M else "steady"


def wilson(k, n, z=1.96):
    if n == 0:
        return None, None
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return round(max(0.0, c - h), 4), round(min(1.0, c + h), 4)


def glitchy(feats):
    """Stations whose level jumped more than GLITCH_JUMP_M in one hour."""
    jump = feats.sort_values("time").groupby("station_id")["river_level_m"].apply(lambda v: v.diff().abs().max())
    return set(jump[jump > GLITCH_JUMP_M].index)


def table(feats):
    """{level: one row per fill band: [n, k, n_falling, k_falling, n_steady, k_steady, n_rising, k_rising]}.
    n = hours below the level with 24 h ahead read, k = how many reached it. Counts only: the app
    works out k / n and skips cells under MIN_HOURS."""
    f = feats.dropna(subset=[PEAK, "level_above_normal", "level_change_3h"])
    out = {}
    for lv in LEVELS:
        span = f[LEVEL_SPANS[lv]]
        g = f[(span > 0) & (f["level_above_normal"] < span)].copy()
        g["band"] = (g["level_above_normal"] / span.loc[g.index]).map(fill_band)
        g["trend"] = g["level_change_3h"].map(trend_of)
        g["hit"] = g["level_above_normal"] + g[PEAK] >= span.loc[g.index]
        rows = []
        for b in range(len(FILL_EDGES)):
            gb = g[g["band"] == b]
            row = [len(gb), int(gb["hit"].sum())]
            for t in TRENDS:
                gt = gb[gb["trend"] == t]
                row += [len(gt), int(gt["hit"].sum())]
            rows.append(row)
        out[lv] = rows
    return out


def make(raw, stations):
    clean = clean_readings(raw)
    feats = build_features(clean, stations)
    dropped = glitchy(feats)
    feats = feats[~feats["station_id"].isin(dropped)]
    times = pd.to_datetime(clean["time"], utc=True)
    return {
        "schema": 1,
        "method": "share of past hours, from the same fill band and 3-hour trend, that reached the level "
                  "within 24 hours (ml/flood_ml/history_chance.py)",
        "horizon_hours": 24,
        "fill_edges": list(FILL_EDGES),
        "trend_m": TREND_M,
        "min_hours": MIN_HOURS,
        "from": times.min().strftime("%Y-%m-%d"),
        "to": times.max().strftime("%Y-%m-%d"),
        "stations": int(feats["station_id"].nunique()),
        "left_out": sorted(dropped),
        "levels": table(feats),
        "by_station": {sid: table(g) for sid, g in feats.groupby("station_id")},
    }


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--stations", required=True)
    p.add_argument("--readings", required=True)
    p.add_argument("--out", required=True)
    a = p.parse_args()
    stations = json.loads(Path(a.stations).read_text(encoding="utf-8"))
    t = make(pd.read_csv(a.readings, dtype={"station_id": str}), stations)
    Path(a.out).write_text(json.dumps(t, separators=(",", ":")), encoding="utf-8")
    print(f"{a.out}: {t['stations']} stations, {t['from']} to {t['to']}, left out (sensor jumps): {t['left_out']}")
    for lv, rows in t["levels"].items():
        print(f"  {lv} (all stations): " + ", ".join(
            f"band {i}: {r[1]}/{r[0]} = {r[1] / r[0]:.1%} (95% {wilson(r[1], r[0])[0]:.1%}-{wilson(r[1], r[0])[1]:.1%})"
            for i, r in enumerate(rows) if r[0]))


if __name__ == "__main__":
    main()

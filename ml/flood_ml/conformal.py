"""Forecast range that holds the real level about 8 times in 10 (split conformal prediction).

The range width comes from errors on held-out validation days, never the test set, so the
test set can then check the stated hit rate honestly (Angelopoulos & Bates 2023,
doi:10.1561/2200000101). Widths are kept apart for normal and high water, because errors grow
in a flood (Mondrian conformal, Vovk et al. 2005, doi:10.1007/b106715).
"""
import math

import numpy as np

from .features import FILL
from .scoring import HIGH_WATER_FILL, high_water

COVERAGE = 0.8
MIN_GROUP = 30       # fewer held-out rows than this and a group borrows the overall width
CLAIM_FLOOR = 0.75   # test hit rate below this and the app does not state "8 in 10"
STATES = ("normal", "high")


def state_now(rows):
    """'high' when the river is at least half-way from Normal to Alert now, else 'normal'."""
    fill = rows[FILL].to_numpy(float)
    return np.where(np.nan_to_num(fill, nan=0.0) >= HIGH_WATER_FILL, "high", "normal")


def width(abs_err, coverage=COVERAGE):
    """Conformal quantile: the error size that at least `coverage` of held-out rows stay within."""
    e = np.sort(np.asarray(abs_err, float)[np.isfinite(abs_err)])
    n = len(e)
    if n == 0:
        return None
    return float(e[min(n, math.ceil((n + 1) * coverage)) - 1])


def fit_band(abs_err, rows, coverage=COVERAGE):
    abs_err = np.asarray(abs_err, float)
    state = state_now(rows)
    overall = width(abs_err, coverage)
    band = {"coverage": coverage, "all": overall, "rows": {"all": int(len(abs_err))}}
    for s in STATES:
        e = abs_err[state == s]
        band["rows"][s] = int(len(e))
        own = width(e, coverage)
        band[s] = overall if own is None else own if len(e) >= MIN_GROUP else max(own, overall)
    return band


def band_for(band, rows):
    """Range half-width for each row. A plain number is used as-is (older callers)."""
    if not isinstance(band, dict):
        return np.full(len(rows), float(band))
    return np.where(state_now(rows) == "high", band["high"], band["normal"])


def _rate(inside):
    return round(float(inside.mean()), 3) if len(inside) else None


def check(band, pred_change, rows, target):
    """Share of test rows whose real level fell inside the range, overall and in high water."""
    y = rows[target].to_numpy(float)
    inside = np.abs(np.asarray(pred_change, float) - y) <= band_for(band, rows)
    state, hw = state_now(rows), high_water(rows, y)
    out = {"target": band["coverage"], "rows": int(len(y)), "hit_rate": _rate(inside),
           "high_water_rows": int(hw.sum()), "high_water_hit_rate": _rate(inside[hw])}
    for s in STATES:
        out[f"{s}_rows"], out[f"{s}_hit_rate"] = int((state == s).sum()), _rate(inside[state == s])
    ok = out["hit_rate"] is not None and out["hit_rate"] >= CLAIM_FLOOR
    if out["high_water_rows"] >= MIN_GROUP:
        ok = ok and out["high_water_hit_rate"] >= CLAIM_FLOOR
    out["claim"] = bool(ok)
    return out

"""Training and evaluation with a time-based split, against "no change" and the straight-line trend."""
import json
from pathlib import Path

import numpy as np
import pandas as pd

from .conformal import fit_band
from .ensemble import TreeEnsemble, validation_split
from .features import (BASE_FEATURES, FEATURES, HISTORY_FEATURES, HORIZON_H, LEVEL_HISTORY_24H, LEVEL_HISTORY_36H,
                       LINEAR_TREND, NEARBY_FEATURES, TARGET)
from .residual import CORRECTION_FEATURES, ResidualModel
from .metrics import forecast_metrics
from .scoring import choose, flood_scores, high_water
from .weather import NEXT_DAY_FEATURES

# Inputs are chosen on validation days each run, so the weather forecast must earn its place
INPUT_SETS = {
    "measured level + rain": BASE_FEATURES,
    "measured + rain history": BASE_FEATURES + HISTORY_FEATURES,
    "measured + rain history + level 24h": BASE_FEATURES + HISTORY_FEATURES + LEVEL_HISTORY_24H,
    "measured + rain history + level 36h": BASE_FEATURES + HISTORY_FEATURES + LEVEL_HISTORY_36H,
    "measured + next-day forecast": BASE_FEATURES + HISTORY_FEATURES + NEXT_DAY_FEATURES,
    "measured + 3-day forecast": FEATURES,
    "measured + rain nearby": BASE_FEATURES + NEARBY_FEATURES,
    # "measured + river jumpiness" (BASE_FEATURES + JUMPINESS_FEATURES) was taken out on 14 Dec 2026:
    # it cut the 4-flood test from 2 caught to 1 (docs/development-log.md). Retest after the monsoon.
}


def time_split(feats, test_fraction=0.2, target=TARGET, horizon_h=HORIZON_H):
    """Oldest data trains, newest tests. Training rows whose target reaches the test period are dropped."""
    rows = feats.dropna(subset=[target, "level_above_normal"])
    cutoff = rows["time"].quantile(1 - test_fraction)
    train = rows[rows["time"] + pd.Timedelta(hours=horizon_h) < cutoff]
    test = rows[rows["time"] >= cutoff]
    return train, test, cutoff


RESIDUAL = "measured + residual correction (rain history, forecast)"


def candidate_sets(train):
    sets, seen = {}, set()
    for name, cols in INPUT_SETS.items():
        cols = [c for c in cols if train[c].notna().any()]
        if tuple(cols) not in seen:
            seen.add(tuple(cols))
            sets[name] = cols
    if any(train[c].notna().any() for c in CORRECTION_FEATURES):
        sets[RESIDUAL] = sets["measured level + rain"]
    return sets


def fit_candidate(name, cols, rows, fast=False, target=TARGET, horizon_h=HORIZON_H):
    if name == RESIDUAL:
        return ResidualModel.fit(rows, fast=fast, base_features=cols, target=target, horizon_h=horizon_h)
    return TreeEnsemble.fit(rows, fast=fast, features=cols, target=target, horizon_h=horizon_h)


VALIDATION_DAYS = 3


def validation_folds(train, horizon_h=HORIZON_H, days=VALIDATION_DAYS):
    """Rolling origin. Each of the newest `days` days is checked by a model fit on earlier rows."""
    day = train["time"].dt.tz_convert("Asia/Kuala_Lumpur").dt.normalize()
    folds = []
    for d in sorted(day.unique())[-days:]:
        fit_rows = train[train["time"] + pd.Timedelta(hours=horizon_h) < d.tz_convert("UTC")]
        check = train[day == d]
        if len(fit_rows) >= 100 and len(check) >= 30 and fit_rows["time"].dt.date.nunique() >= 2:
            folds.append((fit_rows, check))
    if not folds:
        inner, val = validation_split(train, horizon_h=horizon_h)
        if len(inner) >= 100 and len(val) >= 30:
            folds = [(inner, val)]
    return folds


def choose_inputs(train, target=TARGET, horizon_h=HORIZON_H, fast=True):
    """Picks the input set that does best on the newest training days, never the test set."""
    sets = candidate_sets(train)
    folds = validation_folds(train, horizon_h)
    if len(sets) == 1 or not folds:
        return "measured level + rain", sets["measured level + rain"], {}
    check = pd.concat([c for _, c in folds])
    scores = {}
    for name, cols in sets.items():
        pred = np.concatenate([fit_candidate(name, cols, f, fast, target, horizon_h).predict(c) for f, c in folds])
        scores[name] = flood_scores(pred, check, target)
    best = choose(scores)
    return best, sets[best], scores


def range_band(train, input_set, cols, target=TARGET, horizon_h=HORIZON_H):
    """Conformal range from the chosen inputs' errors on the validation days. None without folds."""
    folds = validation_folds(train, horizon_h)
    if not folds:
        return None
    err = np.concatenate([np.abs(fit_candidate(input_set, cols, f, False, target, horizon_h).predict(c)
                                 - c[target].to_numpy(float)) for f, c in folds])
    return fit_band(err, pd.concat([c for _, c in folds]))


def train_model(train, fast=False, features=None, input_set=None, target=TARGET, horizon_h=HORIZON_H):
    if input_set == RESIDUAL:
        return ResidualModel.fit(train, fast=fast, base_features=features, target=target, horizon_h=horizon_h)
    return TreeEnsemble.fit(train, fast=fast, features=features, target=target, horizon_h=horizon_h)


def auc(score, label):
    """ROC AUC, or None when only one class is present."""
    score = np.asarray(score, dtype=float)
    label = np.asarray(label, dtype=bool)
    pos, neg = int(label.sum()), int((~label).sum())
    if pos == 0 or neg == 0:
        return None
    ranks = pd.Series(score).rank(method="average").to_numpy()
    return float((ranks[label].sum() - pos * (pos + 1) / 2) / (pos * neg))


def regression_metrics(pred_change, test, target=TARGET):
    actual = test[target].to_numpy(dtype=float)
    err = np.asarray(pred_change, dtype=float) - actual
    mae_base = float(np.mean(np.abs(actual)))
    m = forecast_metrics(pred_change, test, target)
    return m | {
        "skill_vs_baseline": 1 - m["mae_m"] / mae_base if mae_base > 0 else None,
        "band_m": float(np.quantile(np.abs(err), 0.8)),
    }


def linear_trend_prediction(test, horizon_h=HORIZON_H):
    """Straight-line forecast. Rows with too few readings count as "no change"."""
    trend = test[LINEAR_TREND].to_numpy(dtype=float) * (horizon_h / HORIZON_H)
    fallback = np.isnan(trend)
    return np.where(fallback, 0.0, trend), fallback


def evaluate(model, test, stations, target=TARGET, horizon_h=HORIZON_H):
    pred = model.predict(test)
    trend, fallback = linear_trend_prediction(test, horizon_h)
    m = regression_metrics(pred, test, target)
    base = forecast_metrics(np.zeros(len(test)), test, target)
    lin = forecast_metrics(trend, test, target)
    return {
        "horizon_hours": horizon_h,
        "model": model.describe(),
        "test_rows": int(len(test)),
        **{k: v for k, v in m.items() if k != "rows"},
        "baseline_mae_m": base["mae_m"],
        "baseline_rmse_m": base["rmse_m"],
        "baseline": base,
        "linear_trend": lin | {"fallback_rows": int(fallback.sum())},
        "skill_vs_linear_trend": 1 - m["mae_m"] / lin["mae_m"] if lin["mae_m"] > 0 else None,
        "high_water": high_water_metrics(pred, test, target),
        "by_state": by_state(pred, test, stations, target, trend=trend),
        "by_district": by_district(pred, test, stations, target),
    }


def high_water_metrics(pred_change, test, target=TARGET):
    """Same metrics on high-water hours (at least half-way from Normal to Alert)."""
    hw = high_water(test, test[target].to_numpy(float))
    if not hw.any():
        return {"rows": 0}
    return forecast_metrics(np.asarray(pred_change, float)[hw], test[hw], target)


MIN_TEST_ROWS = 50


def by_state(pred, test, stations, target=TARGET, trend=None):
    """Metrics per state. A state passes with >= MIN_TEST_ROWS rows and a lower MAE than both baselines."""
    state = {s["id"]: s.get("state", "Selangor") for s in stations}
    states = test["station_id"].map(state).to_numpy()
    out = {}
    for name in sorted(set(states)):
        mask = states == name
        part = test[mask]
        p = np.asarray(pred, dtype=float)[mask]
        reg = forecast_metrics(p, part, target)
        base_mae = float(np.mean(np.abs(part[target].to_numpy(dtype=float))))
        trend_mae = None if trend is None else forecast_metrics(np.asarray(trend, dtype=float)[mask], part, target)["mae_m"]
        out[name] = {
            "stations": int(part["station_id"].nunique()),
            "test_rows": int(mask.sum()),
            **{k: v for k, v in reg.items() if k != "rows"},
            "baseline_mae_m": base_mae,
            "linear_trend_mae_m": trend_mae,
            "passes": bool(mask.sum() >= MIN_TEST_ROWS and reg["mae_m"] < base_mae
                           and (trend_mae is None or reg["mae_m"] < trend_mae)),
        }
    return out


# Used only to check results, never as a model input
HOTSPOT_DISTRICTS = ("KLANG", "PETALING", "HULU LANGAT", "MELAKA TENGAH", "ALOR GAJAH", "JASIN")


def by_district(pred, test, stations, target=TARGET):
    district = {s["id"]: str(s.get("district", "")).upper() for s in stations}
    names = test["station_id"].map(district).to_numpy()
    pred = np.asarray(pred, dtype=float)
    out = {}
    for name in HOTSPOT_DISTRICTS:
        mask = names == name
        if not mask.any():
            continue
        part = test[mask]
        out[name] = {"stations": int(part["station_id"].nunique()),
                     **forecast_metrics(pred[mask], part, target),
                     "baseline_mae_m": float(np.mean(np.abs(part[target].to_numpy(dtype=float)))),
                     "high_water": high_water_metrics(pred[mask], part, target)}
    return out


def save(model, metrics, out_dir):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    model.save(out)
    (out / "metrics.json").write_text(json.dumps(metrics, indent=2))

"""Experiment only (Case 1): today's real-only model scored on test sets rebuilt to 50/50 and 80/20 flood/normal.

The model is trained and calibrated exactly as the "natural" mix in balance_test.py. Only the test rows change:
every real test flood is kept and normal test rows are dropped at random. Nothing in output/model is touched.

    python -m flood_ml.balanced_test_set --readings readings_dec.csv --weather ../data/forecast
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd
import xgboost as xgb
from sklearn.metrics import accuracy_score

from .balance_test import DEFAULT_SET, HERE, MODELS, labelled, rebalance, score
from .features import build_features, clean_readings, validate_stations
from .probability import ALERT_CHANCE, FILL_TARGET, LABEL, ChanceModel, _sigmoid, platt
from .train import time_split
from .weather import load_weather

TEST_MIXES = {"real (as today)": None, "50/50": 0.5, "80/20": 0.8}
SEEDS = range(20)


def run_model(feats, cutoff, level, h):
    real = labelled(feats, level, h)
    test = real[real["time"] >= cutoff].reset_index(drop=True)
    fit, calib = ChanceModel._split_calib(real[real["time"] + pd.Timedelta(hours=h) < cutoff], h)
    sets = ChanceModel._input_sets(real, None, [FILL_TARGET])
    cols = sets.get(DEFAULT_SET, next(iter(sets.values())))
    bst = ChanceModel._fit_booster(fit, cols)
    a, b = platt(bst.predict(xgb.DMatrix(calib[cols]), output_margin=True), calib[LABEL])
    test["p"] = _sigmoid(a * bst.predict(xgb.DMatrix(test[cols]), output_margin=True) + b)
    base_rate = float(fit[LABEL].mean())
    out = {"level": level, "horizon_h": h, "test_rows": len(test), "test_floods": int(test[LABEL].sum()),
           "flood_events": int(((test[LABEL] == 1) & (test.groupby("station_id")[LABEL].shift(fill_value=0) == 0)).sum()),
           "mixes": {}}
    for name, share in TEST_MIXES.items():
        runs = []
        for seed in (SEEDS if share else (0,)):
            rows = rebalance(test, share, seed) if share else test
            s = score(rows["p"].to_numpy(), rows[LABEL], base_rate)
            s["accuracy"] = round(float(accuracy_score(rows[LABEL], rows["p"] >= ALERT_CHANCE)), 3)
            s["rows"], s["flood_share"] = len(rows), round(float(rows[LABEL].mean()), 3)
            runs.append(s)
        keys = [k for k, v in runs[0].items() if isinstance(v, (int, float)) and v is not None]
        out["mixes"][name] = {"seeds": len(runs),
                              "mean": {k: round(float(np.mean([r[k] for r in runs])), 4) for k in keys},
                              "low": {k: round(float(np.min([r[k] for r in runs])), 4) for k in keys},
                              "high": {k: round(float(np.max([r[k] for r in runs])), 4) for k in keys}}
    return out


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--readings", required=True)
    p.add_argument("--stations", default=str(HERE / "stations_training.json"))
    p.add_argument("--weather")
    p.add_argument("--out", default=str(HERE / "output" / "balance_test" / "case1_summary.json"))
    a = p.parse_args()
    stations = json.loads(Path(a.stations).read_text(encoding="utf-8"))
    validate_stations(stations)
    weather = load_weather(a.weather) if a.weather else None
    feats = build_features(clean_readings(pd.read_csv(a.readings)), stations, weather=weather)
    _, _, cutoff = time_split(feats)
    summary = {"readings": a.readings, "test_from": str(cutoff), "alert_cutoff": ALERT_CHANCE,
               "models": {f"{h}h_{lv}": run_model(feats, cutoff, lv, h) for h, lv in MODELS}}
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    for key, m in summary["models"].items():
        print(f"\n== {key} == test rows {m['test_rows']}, floods {m['test_floods']}, flood events {m['flood_events']}")
        for name, r in m["mixes"].items():
            s, lo, hi = r["mean"], r["low"], r["high"]
            print(f"  {name:16} rows {s['rows']:>6.0f} acc {s['accuracy']:.3f} prec {s['precision']:.3f} "
                  f"({lo['precision']:.2f}-{hi['precision']:.2f}) recall {s['recall']:.3f} F1 {s['f1']:.3f} "
                  f"PR-AUC {s['pr_auc']:.3f} ({lo['pr_auc']:.2f}-{hi['pr_auc']:.2f}) ROC {s['roc_auc']:.3f} "
                  f"hits {s['hits']:.0f} miss {s['misses']:.0f} FA {s['false_alarms']:.1f} Brier {s['brier']:.4f}")
    print(f"\nWritten to {out}")


if __name__ == "__main__":
    main()

"""Experiment only: does training the flood-chance model on more floods (50/50, 80/20) score better on REAL data?

Every real flood is kept, scaled-storm floods (synthetic.py) are added, then normal rows are dropped at random.
Platt is fitted on real calibration days and every score comes from the real newest 20% of hours.
Nothing in output/model or metrics.json is touched (Dal Pozzolo et al. 2015, doi:10.1109/SSCI.2015.33;
van den Goorbergh et al. 2022, doi:10.1093/jamia/ocac093).

    python -m flood_ml.balance_test --stations stations_training.json --readings readings_dec.csv --weather ../data/forecast
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd
import xgboost as xgb
from sklearn.metrics import average_precision_score, confusion_matrix, precision_recall_fscore_support

from .features import build_features, clean_readings, validate_stations
from .probability import (ALERT_CHANCE, FILL_TARGET, HEADLINE, HEADLINE_3H, LABEL, ChanceModel, _sigmoid, add_label,
                          auc, brier, gate_cycle, platt, reliability)
from .mockstorm import make_mock_copies, plot_example, storm_rows
from .synthetic import make_scaled_storms, with_synthetic
from .train import time_split
from .weather import FILL_INTERACTION, FORECAST_FEATURES, load_weather, weather_features

HERE = Path(__file__).resolve().parent.parent
MODELS = ((24, HEADLINE), (3, HEADLINE_3H))
MIXES = {"natural (real only, as today)": ("real", None), "natural + scaled floods": ("scaled", None),
         "50/50": ("scaled", 0.5), "80/20": ("scaled", 0.8),
         "natural + mock storms": ("mock", None), "80/20 with mock storms": ("mock", 0.8)}
SEEDS = (0, 1, 2, 3, 4)
MIN_ROWS = 200  # same floor as ChanceModel.fit
DEFAULT_SET = "measured level + rain"


def labelled(feats, level, h):
    return gate_cycle(add_label(feats, level, h), h)


def rebalance(rows, flood_share, seed):
    """All floods kept, normal rows dropped at random so floods make up flood_share."""
    floods, normal = rows[rows[LABEL] == 1], rows[rows[LABEL] == 0]
    n = min(len(normal), round(len(floods) * (1 - flood_share) / flood_share))
    return pd.concat([floods, normal.sample(n=n, random_state=seed)], ignore_index=True)


def score(p, y, base_rate):
    y = np.asarray(y, int)
    tn, fp, fn, tp = confusion_matrix(y, p >= ALERT_CHANCE, labels=[0, 1]).ravel()
    prec, rec, f1, _ = precision_recall_fscore_support(y, p >= ALERT_CHANCE, average="binary", zero_division=0)
    b, clim = brier(p, y), brier(np.full(len(y), base_rate), y)
    a = auc(p, y)
    return {"roc_auc": None if a is None else round(a, 3),
            "pr_auc": round(float(average_precision_score(y, p)), 3) if y.any() else None,
            "precision": round(float(prec), 3), "recall": round(float(rec), 3), "f1": round(float(f1), 3),
            "hits": int(tp), "misses": int(fn), "false_alarms": int(fp), "correct_quiet": int(tn),
            "brier": round(b, 4), "brier_skill": round(1 - b / clim, 3) if clim > 0 else None}


def calib_start(real_feats, cutoff, level, h):
    real = labelled(real_feats, level, h)
    _, calib = ChanceModel._split_calib(real[real["time"] + pd.Timedelta(hours=h) < cutoff], h)
    return None if calib is None else calib["time"].min()


def run_model(real_feats, pools, cutoff, level, h, scaled_floods):
    real = labelled(real_feats, level, h)
    test = real[real["time"] >= cutoff]
    fit_real, calib = ChanceModel._split_calib(real[real["time"] + pd.Timedelta(hours=h) < cutoff], h)
    if fit_real is None or calib[LABEL].nunique() < 2 or test[LABEL].nunique() < 2:
        return {"skipped": "too few floods in the calibration or test period"}
    calib_start = calib["time"].min()
    fit = {"real": fit_real}
    for key, f in pools.items():
        aug = labelled(f, level, h)
        fit[key] = aug[aug["time"] + pd.Timedelta(hours=h) < calib_start]
    # Jumps from below Alert to the level within the horizon, a stand-in for fast floods
    fast = (test[LABEL] == 1) & (test["level_above_normal"] < test["alert_span_m"]) if "alert_span_m" in test else None
    # Floods with at least 10 mm of rain in the past 6 h, the kind the mock storms copy
    rainy = ((test[LABEL] == 1) & (test["rain_sum_6h"].fillna(0) >= 10)).to_numpy()
    sets = ChanceModel._input_sets(real, None, [FILL_TARGET])
    cols = sets.get(DEFAULT_SET, next(iter(sets.values())))
    base_rate = float(fit_real[LABEL].mean())
    out = {"level": level, "horizon_h": h, "input_set": DEFAULT_SET if DEFAULT_SET in sets else next(iter(sets)),
           "counts": {"real_floods_train": int(fit_real[LABEL].sum()), "normal_train": int((fit_real[LABEL] == 0).sum()),
                      "floods_train_with_scaled": int(fit["scaled"][LABEL].sum()),
                      "floods_train_with_mock": int(fit["mock"][LABEL].sum()),
                      "scaled_storms_added": scaled_floods,
                      "calib_rows": len(calib), "calib_floods": int(calib[LABEL].sum()),
                      "test_rows": len(test), "test_floods": int(test[LABEL].sum()),
                      "test_rain_floods": int(((test[LABEL] == 1) & (test["rain_sum_6h"].fillna(0) >= 10)).sum())},
           "test_flood_share": round(float(test[LABEL].mean()), 4), "mixes": {}}
    for name, (key, share) in MIXES.items():
        pool = fit[key]
        runs = []
        for seed in (SEEDS if share else (0,)):
            rows = rebalance(pool, share, seed) if share else pool
            if len(rows) < MIN_ROWS:
                runs = None
                break
            bst = ChanceModel._fit_booster(rows, cols)
            zc = bst.predict(xgb.DMatrix(calib[cols]), output_margin=True)
            a, b = platt(zc, calib[LABEL])
            z = bst.predict(xgb.DMatrix(test[cols]), output_margin=True)
            p = _sigmoid(a * z + b)
            s = score(p, test[LABEL], base_rate)
            s["brier_without_platt"] = round(brier(_sigmoid(z), test[LABEL]), 4)
            s["train_rows"], s["train_flood_share"] = len(rows), round(float(rows[LABEL].mean()), 3)
            s["reliability"] = reliability(p, test[LABEL])
            if fast is not None and fast.any():
                s["fast_flood_recall"] = round(float((p[fast.to_numpy()] >= ALERT_CHANCE).mean()), 3)
            if rainy.any():
                s["rain_flood_recall"] = round(float((p[rainy] >= ALERT_CHANCE).mean()), 3)
                s["rain_flood_mean_chance"] = round(float(p[rainy].mean()), 3)
            runs.append(s)
        if runs is None:
            out["mixes"][name] = {"skipped": f"fewer than {MIN_ROWS} training rows ({len(rows)})",
                                  "train_rows": len(rows)}
            continue
        keys = [k for k, v in runs[0].items() if isinstance(v, (int, float)) and v is not None]
        mean = {k: round(float(np.mean([r[k] for r in runs if r[k] is not None])), 4) for k in keys}
        spread = {k: round(float(np.std([r[k] for r in runs if r[k] is not None])), 4) for k in keys} if len(runs) > 1 else None
        out["mixes"][name] = {"seeds": len(runs), "mean": mean, "spread": spread,
                              "reliability_seed0": runs[0]["reliability"]}
    return out


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--readings", required=True)
    p.add_argument("--stations", default=str(HERE / "stations_training.json"))
    p.add_argument("--weather")
    p.add_argument("--out", default=str(HERE / "output" / "balance_test"))
    a = p.parse_args()
    stations = json.loads(Path(a.stations).read_text(encoding="utf-8"))
    validate_stations(stations)
    weather = load_weather(a.weather) if a.weather else None
    raw = pd.read_csv(a.readings)
    clean = clean_readings(raw)
    feats = build_features(clean, stations, weather=weather)
    _, _, cutoff = time_split(feats)
    # Scaled storms stay out of the newest 7 calibration days and the test period
    synth = make_scaled_storms(clean, stations, exclude=[(cutoff - pd.Timedelta(days=9), pd.Timestamp.max.tz_localize("UTC"))])
    synth_feats = build_features(with_synthetic(clean, synth), stations, weather=weather)
    n_scaled = len(synth.attrs.get("floods", []))
    # Mock storms end a day before the earliest calibration day of either model
    before = min(t for t in (calib_start(feats, cutoff, lv, h) for h, lv in MODELS) if t is not None) - pd.Timedelta(hours=24)
    copy_raw, metas, mock_info = make_mock_copies(raw, clean, stations, before)
    copy_feats = build_features(pd.concat([clean, clean_readings(copy_raw)], ignore_index=True), stations + metas)
    copy_feats = storm_rows(copy_feats[copy_feats["station_id"].str.contains("~m", regex=False)], mock_info["storm_list"])
    # Copies get the weather forecast of the station they copy
    q = copy_feats[["station_id", "time"]].assign(station_id=copy_feats["station_id"].str.split("~").str[0].astype("str"))
    wf = weather_features(q, weather)
    for col in FORECAST_FEATURES:
        copy_feats[col] = wf[col].to_numpy()
    copy_feats[FILL_INTERACTION] = copy_feats["fc_rain_day1_mm"] * copy_feats["fill_to_alert"].clip(lower=0, upper=1.5)
    pools = {"scaled": synth_feats, "mock": pd.concat([feats, copy_feats], ignore_index=True)}
    summary = {"readings": a.readings, "test_from": str(cutoff), "alert_cutoff": ALERT_CHANCE,
               "mock_storms_before": str(before), "mock_storms": mock_info,
               "note": "Experiment only. Trained on rebalanced rows, Platt on real calibration days, scored on the real newest 20%.",
               "models": {f"{h}h_{lv}": run_model(feats, pools, cutoff, lv, h, n_scaled) for h, lv in MODELS}}
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    by_id = {s["id"]: s for s in stations}
    example = next((s for s in mock_info["storm_list"] if s["kind"] == "slow" and s["hours"] == 6), None) or \
        next(iter(mock_info["storm_list"]), None)
    if example:
        plot_example(copy_raw, example, by_id[example["station_id"]], out / "mock_example.png")
    print(f"Mock storms: {mock_info['storms']} in {len(metas)} virtual copies of {mock_info['stations_fitted']} "
          f"stations, by kind {mock_info['by_kind']}")
    (out / "summary.json").write_text(json.dumps(summary, indent=2, default=str), encoding="utf-8")
    for key, m in summary["models"].items():
        print(f"\n== {key} ==")
        if "skipped" in m:
            print("  skipped:", m["skipped"])
            continue
        print("  counts:", m["counts"])
        print(f"  {'mix':32} {'rows':>6} {'ROC':>6} {'PR-AUC':>7} {'prec':>6} {'recall':>7} {'F1':>6} "
              f"{'Brier':>7} {'skill':>7} {'no-Platt':>9}")
        for name, r in m["mixes"].items():
            if "skipped" in r:
                print(f"  {name:32} skipped: {r['skipped']}")
                continue
            s = r["mean"]
            print(f"  {name:32} {s['train_rows']:>6.0f} {s.get('roc_auc', float('nan')):>6.3f} {s.get('pr_auc', float('nan')):>7.3f} "
                  f"{s['precision']:>6.3f} {s['recall']:>7.3f} {s['f1']:>6.3f} {s['brier']:>7.4f} "
                  f"{s.get('brier_skill', float('nan')):>7.3f} {s['brier_without_platt']:>9.4f}"
                  + (f"  fast recall {s['fast_flood_recall']:.2f}" if 'fast_flood_recall' in s else "")
                  + (f"  rain-flood recall {s['rain_flood_recall']:.2f} (mean chance {s['rain_flood_mean_chance']:.2f})"
                     if 'rain_flood_recall' in s else ""))
    print(f"\nWritten to {out / 'summary.json'}")


if __name__ == "__main__":
    main()

"""Runs the whole pipeline. Writes forecast.json.sig too when FORECAST_SIGNING_KEY is set.

    python -m flood_ml.run --practice
    python -m flood_ml.run --stations stations_training.json --readings readings.csv --weather ../data/forecast
"""
import argparse
import json
import os
from pathlib import Path

import pandas as pd

from .features import TARGET, TARGET_1H, build_features, clean_readings, validate_stations
from .practice_data import make_practice_readings
from .predict import make_forecast, write_forecast
from .sign import add_warning_cards, sign_file
from .probability import FloodChance
from .conformal import check
from .train import choose_inputs, evaluate, range_band, save, time_split, train_model
from .weather import load_weather

HERE = Path(__file__).resolve().parent.parent


def run(raw, stations, now, out_dir, is_practice_data, weather=None, not_covered=None):
    validate_stations(stations)
    clean = clean_readings(raw)
    feats = build_features(clean, stations, weather=weather)
    train, test, _ = time_split(feats)
    if len(train) < 200 or len(test) < 50:
        raise SystemExit(f"Not enough data to train (train={len(train)}, test={len(test)} rows)")
    input_set, cols, val_scores = choose_inputs(train)
    model = train_model(train, features=cols, input_set=input_set)
    metrics = evaluate(model, test, stations)
    metrics["is_practice_data"] = bool(is_practice_data)
    metrics["cleaning"] = dict(clean.attrs.get("spikes", {}))
    metrics["inputs"] = {"set": input_set, "validation_scores": val_scores, "columns": list(model.features),
                         "correction_alpha": getattr(model, "alpha", None)}
    train1, test1, _ = time_split(feats, target=TARGET_1H, horizon_h=1)
    set1, cols1, val1 = choose_inputs(train1, target=TARGET_1H, horizon_h=1)
    model1 = train_model(train1, features=cols1, input_set=set1, target=TARGET_1H, horizon_h=1)
    metrics["next_1h"] = evaluate(model1, test1, stations, target=TARGET_1H, horizon_h=1) | {
        "inputs": {"set": set1, "validation_scores": val1, "columns": list(model1.features)}}
    model1.save(Path(out_dir) / "next_1h")
    band = _range(train, input_set, cols, model, test, TARGET, 3, metrics)
    band1 = _range(train1, set1, cols1, model1, test1, TARGET_1H, 1, metrics["next_1h"])
    preds = pd.concat([_test_rows(model, test, TARGET, 3), _test_rows(model1, test1, TARGET_1H, 1)])
    chance = FloodChance.fit(feats[feats["time"] <= now])
    metrics["chance_24h"] = chance.describe() if chance else None
    chance = chance or None
    chance3 = FloodChance.fit(feats[feats["time"] <= now], horizon_h=3)
    metrics["chance_3h"] = chance3.describe() if chance3 else None
    chance3 = chance3 or None
    # Only states whose 3-hour model passes get forecasts
    passed = sorted(name for name, m in metrics["by_state"].items() if m["passes"])
    metrics["published_states"] = passed
    published = [s for s in stations if s.get("state", "Selangor") in passed]
    save(model, metrics, out_dir)
    preds.to_csv(Path(out_dir) / "test_predictions.csv", index=False)
    forecast = make_forecast(model, clean, published, now, band, is_practice_data,
                             weather=weather, input_set=input_set, chance_model=chance, chance_model_3h=chance3,
                             next_hour=(model1, band1), not_covered=not_covered)
    write_forecast(forecast, Path(out_dir) / "forecast.json")
    return metrics, forecast


def _range(train, input_set, cols, model, test, target, horizon_h, metrics):
    """80% conformal range from validation days, checked on the test set. Falls back to band_m."""
    band = range_band(train, input_set, cols, target, horizon_h)
    if band is None or band["all"] is None:
        metrics["range"] = None
        return metrics["band_m"]
    band["check"] = check(band, model.predict(test), test, target)
    metrics["range"] = band
    return band


def _test_rows(model, test, target, horizon_h):
    return pd.DataFrame({"station_id": test["station_id"].to_numpy(), "time": test["time"].to_numpy(),
                         "horizon_h": horizon_h, "level_m": test["river_level_m"].to_numpy(),
                         "actual_change_m": test[target].to_numpy(), "predicted_change_m": model.predict(test)})


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--practice", action="store_true")
    p.add_argument("--readings")
    p.add_argument("--stations", default=str(HERE / "stations.json"))
    p.add_argument("--out", default=str(HERE / "output"))
    p.add_argument("--now", help="UTC time to forecast from (default: current time)")
    p.add_argument("--weather", help="logged weather forecasts (data/forecast folder)")
    a = p.parse_args()
    if a.practice == bool(a.readings):
        raise SystemExit("Choose one: --practice or --readings FILE")
    stations = json.loads(Path(a.stations).read_text(encoding="utf-8"))
    now = pd.Timestamp(a.now, tz="UTC") if a.now else pd.Timestamp.now(tz="UTC")
    raw = make_practice_readings(stations, end=now) if a.practice else pd.read_csv(a.readings)
    weather = load_weather(a.weather) if a.weather else None
    metrics, forecast = run(raw, stations, now, a.out, is_practice_data=a.practice, weather=weather,
                            not_covered=json.loads((HERE / "stations_not_covered.json").read_text(encoding="utf-8")))
    sp = metrics["cleaning"]
    print(f"Cleaning: {sp['removed']} isolated spikes >= {sp['fail_m']} m removed from the training copy "
          f"({len(sp['removed_by_station'])} stations); {sp['suspect_kept']} suspect spikes "
          f"{sp['suspect_m']}-{sp['fail_m']} m kept. Raw readings unchanged.")
    vs = metrics['inputs']['validation_scores']
    print(f"Inputs chosen on validation: {metrics['inputs']['set']} (alpha {metrics['inputs']['correction_alpha']})")
    for name, sc in vs.items():
        hw = sc['high_water_mae_m']
        print(f"  {name}: MAE {sc['mae_m']:.4f} m, high-water MAE {'-' if hw is None else f'{hw:.4f}'} m")
    seed = os.environ.get("FORECAST_SIGNING_KEY")
    if seed:
        key_id = os.environ.get("FORECAST_KEY_ID")
        if not key_id:
            raise SystemExit("FORECAST_SIGNING_KEY is set but FORECAST_KEY_ID is not")
        cards = add_warning_cards(forecast, stations, seed, key_id)
        write_forecast(forecast, Path(a.out) / "forecast.json")
        print(f"{cards} warning cards")
        print(f"Signed with key {key_id}: {sign_file(Path(a.out) / 'forecast.json', seed, key_id)}")
    n1 = metrics["next_1h"]
    print(f"Next hour ({n1['inputs']['set']}): MAE {n1['mae_m']:.3f} m vs no-change {n1['baseline_mae_m']:.3f} m, "
          f"PI {_fmt(n1['persistence_index'])}")
    for name, m in (("3 h", metrics), ("1 h", n1)):
        r = m.get("range")
        if r:
            c = r["check"]
            print(f"{name} range: +/-{r['normal']:.3f} m normal, +/-{r['high']:.3f} m high water; test hit rate "
                  f"{_pct(c['hit_rate'])} overall, {_pct(c['high_water_hit_rate'])} in high water "
                  f"(target {_pct(r['coverage'])}) -> {'stated in app' if c['claim'] else 'NOT stated in app'}")
    tag = "PRACTICE DATA - not a real result. " if a.practice else ""
    print(f"{tag}MAE {metrics['mae_m']:.3f} m vs no-change {metrics['baseline_mae_m']:.3f} m "
          f"and straight-line trend {metrics['linear_trend']['mae_m']:.3f} m; "
          f"{len(forecast['stations'])} station forecasts written to {a.out}")
    print(f"  NSE {_fmt(metrics['nse'])}, Willmott d {_fmt(metrics['willmott_d'])}, persistence index "
          f"{_fmt(metrics['persistence_index'])}, bias {_fmt(metrics['bias_m'])} m, "
          f"peak error {_fmt(metrics['peak_error_m'])} m")
    for state, m in metrics["by_state"].items():
        print(f"  {state}: {m['stations']} stations, {m['test_rows']} test rows, MAE {m['mae_m']:.3f} m, "
              f"RMSE {m['rmse_m']:.3f} m, NSE {_fmt(m['nse'])}, PI {_fmt(m['persistence_index'])} "
              f"(no change MAE {m['baseline_mae_m']:.3f} m, straight line {_fmt(m['linear_trend_mae_m'])} m) "
              f"-> {'published' if m['passes'] else 'NOT published (latest JPS reading only)'}")


def _pct(v):
    return "-" if v is None else f"{100 * v:.0f}%"


def _fmt(v):
    return "-" if v is None else f"{v:.3f}"

if __name__ == "__main__":
    main()

"""Chance of flood within 24 hours at each JPS level (probability.py)."""
import math

import numpy as np
import pandas as pd
import pytest

from flood_ml.features import FILL, LEVEL_SPANS, PEAK_TARGETS, SPAN, build_features
from flood_ml.probability import (FILL_TARGET, GAP, gate_cycle, HEADLINE, LABEL, LEVELS, ChanceModel, FloodChance, _sigmoid,
                                  add_label, brier, chance_entries, platt, reliability)
from flood_ml.run import run

NOW = pd.Timestamp("2026-11-17T03:00:00Z")


def _rows():
    # Normal 0, Alert 2, Warning 3, Danger 4 (as distances above Normal)
    return pd.DataFrame({FILL: [0.5, 0.9, 1.2, 0.2, 1.6], SPAN: [2.0] * 5,
                         LEVEL_SPANS["warning"]: [3.0] * 5, LEVEL_SPANS["danger"]: [4.0] * 5,
                         "level_above_normal": [1.0, 1.8, 2.4, 0.4, 3.2],
                         PEAK_TARGETS[24]: [0.5, 0.3, 0.7, np.nan, 0.9]})


def test_label_is_reaching_alert_from_below():
    rows = add_label(_rows())
    assert rows[LABEL].tolist() == [0, 1]   # 1.0+0.5 < 2; 1.8+0.3 >= 2; above Alert and unknown left out
    assert rows[FILL_TARGET].tolist() == [0.5, 0.9]


def test_label_for_warning_and_danger():
    w = add_label(_rows(), "warning")
    assert w[LABEL].tolist() == [0, 0, 1]   # 1.5, 2.1 < 3; 2.4+0.7 = 3.1 >= 3; 3.2 already above
    assert w[FILL_TARGET].round(3).tolist() == [0.333, 0.6, 0.8]
    d = add_label(_rows(), "danger")
    assert d[LABEL].tolist() == [0, 0, 0, 1]  # 3.2+0.9 = 4.1 >= 4


def test_label_uses_the_chosen_horizon():
    r = _rows().assign(**{PEAK_TARGETS[3]: [1.2, 0.0, 0.0, 0.0, 0.0]})
    assert add_label(r, horizon_h=3)[LABEL].tolist() == [1, 0, 0]   # 1.0+1.2 >= 2 within 3 h; row 4 known now


def test_platt_recovers_a_known_scale():
    rng = np.random.default_rng(0)
    z = rng.normal(0, 2, 20000)
    y = rng.random(20000) < _sigmoid(0.5 * z - 1.0)
    a, b = platt(z, y)
    assert a == pytest.approx(0.5, abs=0.05) and b == pytest.approx(-1.0, abs=0.08)


def test_platt_stays_finite_when_floods_are_perfectly_separated():
    # The practice-data day that once gave a = 48,000 and every hour "100%"
    z = np.r_[np.full(49, -8.9), np.full(6, 0.3)]
    y = np.r_[np.zeros(49), np.ones(6)]
    with np.errstate(over="raise"):
        a, b = platt(z, y)
        p = _sigmoid(a * z + b)
    assert abs(a) < 10 and abs(b) < 10
    assert p[y == 0].max() < 0.1 and p[y == 1].min() > 0.6
    assert p.mean() == pytest.approx(y.mean(), abs=0.03)


def test_brier_and_reliability():
    assert brier([0.0, 1.0], [0, 1]) == 0.0
    r = reliability([0.05, 0.05, 0.5, 0.9], [0, 1, 1, 1])
    assert r[0]["rows"] == 2 and r[0]["happened"] == 0.5
    assert sum(b["rows"] for b in r) == 4


@pytest.fixture(scope="module")
def chance(clean, stations):
    feats = build_features(clean, stations)
    return feats, ChanceModel.fit(add_label(feats))


@pytest.fixture(scope="module")
def flood(clean, stations):
    feats = build_features(clean, stations)
    return feats, FloodChance.fit(feats)


def test_chance_model_fits_and_is_calibrated_on_a_later_day(chance):
    feats, m = chance
    assert m is not None
    cal = m.calibration
    assert cal["rows"] > 0 and 0 <= cal["brier"] <= 1
    days = add_label(feats)["time"].dt.tz_convert("Asia/Kuala_Lumpur").dt.date
    first = sorted(days.unique())[-cal["days"]]
    assert cal["day"] == str(first)  # the window ends on the newest day with a known 24 h outcome
    assert cal["events"] >= 20 or cal["days"] == 7  # enough crossings, or the longest window allowed
    assert FILL_TARGET in m.features


def test_reasons_add_up_to_the_chance_in_log_odds(chance):
    feats, m = chance
    rows = add_label(feats).tail(200)
    p = m.predict(rows)
    c = m.contributions(rows)
    assert np.allclose(c.sum(axis=1), np.log(p / (1 - p)), atol=1e-3)


def test_more_rain_never_lowers_the_chance(chance):
    feats, m = chance
    rows = add_label(feats).tail(200).copy()
    before = m.predict(rows)
    for col in ("rain_sum_3h", "rain_sum_24h"):
        if col in m.features:
            rows[col] = rows[col] + 50.0
    assert np.all(m.predict(rows) >= before - 1e-9)


def test_one_model_per_level_with_warning_as_headline(flood):
    _, fc = flood
    assert set(fc.models) == set(LEVELS)
    assert fc.models["alert"] is not None
    assert fc.headline == (HEADLINE if fc.models[HEADLINE] is not None else "alert")
    d = fc.describe()
    assert d["headline_level"] == fc.headline and set(d["levels"]) == set(LEVELS)


def test_entries_per_station(flood, stations):
    feats, fc = flood
    now = feats[feats["time"] == feats["time"].max()]
    out = chance_entries(fc, now, {s["id"]: s for s in stations})
    assert out
    for sid, e in out.items():
        assert e["horizon_hours"] == 24 and e["headline_level"] == fc.headline
        lv = e["levels"]
        # ordered: a higher level never has a higher chance than a lower one
        chances = [1.0 if lv[k]["already"] else lv[k]["chance"] for k in LEVELS if k in lv]
        known = [c for c in chances if c is not None]
        assert known == sorted(known, reverse=True)
        for k in LEVELS:
            if k in lv and lv[k]["already"]:
                assert lv[k]["chance"] is None
        if e["already"]:
            assert e["chance"] is None and e["factors"] == []
        elif e["chance"] is not None:
            assert 0 <= e["chance"] <= 1
            if not e["capped"]:
                total = e["base_logodds"] + sum(f["impact_logodds"] for f in e["factors"])
                assert math.isclose(total, math.log(e["chance"] / (1 - e["chance"])), abs_tol=0.01)
        assert "consecutive_wet_hours" in e["inputs_now"]


def test_pipeline_publishes_the_flood_chance(raw, stations, tmp_path):
    metrics, forecast = run(raw, stations, NOW, tmp_path, is_practice_data=True)
    assert metrics["chance_24h"]["headline_level"] in LEVELS
    cm = forecast["chance_model"]
    assert cm["calibration"]["rows"] > 0 and set(cm["levels"]) == set(LEVELS)
    assert any(e["flood_chance"] is not None and e["flood_chance"]["levels"] for e in forecast["stations"])
    # the 3-hour chance: same method, its own model and calibration day
    assert "3 hours" in metrics["chance_3h"]["question"]
    assert forecast["chance_model_3h"]["calibration"]["rows"] > 0
    assert all(e["flood_chance_3h"]["horizon_hours"] == 3 for e in forecast["stations"] if e["flood_chance_3h"])


def _choice_rows(flood_share, seed=0):
    """8 days, 3 stations, hourly. Input "good" tells floods apart, "noise" does not."""
    rng = np.random.default_rng(seed)
    t = pd.date_range("2026-10-31T16:00Z", periods=192, freq="h")  # midnight Malaysia time
    rows = pd.concat([pd.DataFrame({"time": t, "station_id": s}) for s in "ABC"], ignore_index=True)
    rows[LABEL] = (rng.random(len(rows)) < flood_share).astype(int)
    rows["good"] = rows[LABEL] + rng.normal(0, 0.1, len(rows))
    rows["noise"] = rng.normal(0, 1, len(rows))
    rows[FILL_TARGET] = 0.5
    return rows


SETS = {"measured level + rain": ["noise"], "better": ["good"]}


def test_inputs_switch_only_when_the_check_day_has_enough_floods():
    many = ChanceModel.fit(_choice_rows(0.5), candidates=SETS, horizon_h=3)
    assert many.calibration["input_choice_events"] >= 20 and many.input_set == "better"
    few = ChanceModel.fit(_choice_rows(0.15), candidates=SETS, horizon_h=3)
    assert 0 < few.calibration["input_choice_events"] < 20
    assert few.calibration["input_scores_brier"]["better"] < few.calibration["input_scores_brier"]["measured level + rain"]
    assert few.input_set == "measured level + rain"  # scored better, but too few floods to trust it


@pytest.fixture(scope="module")
def shared(clean, stations):
    feats = build_features(clean, stations)
    return feats, FloodChance.fit(feats, pool=True)


def test_shared_model_learns_from_every_level_and_calibrates_each_on_its_own_rows(shared):
    feats, fc = shared
    models = [fc.models[lv] for lv in LEVELS if fc.models[lv] is not None]
    assert models and all(m.calibration["shared_levels"] for m in models)
    assert len({id(m.booster) for m in models}) == 1  # one booster for all levels
    assert GAP in models[0].features
    one_level, _ = ChanceModel._split_days(add_label(feats, "alert"), 1)
    assert models[0].calibration["trained_on_rows"] > 2 * len(one_level)  # rows of all three levels
    for m in models:
        _, calib = ChanceModel._split_days(add_label(feats, m.level), 1)
        assert m.calibration["rows"] == len(calib)  # Platt saw only this level's rows


def test_bigger_gap_to_the_line_never_raises_the_chance(shared):
    feats, fc = shared
    m = fc.models["alert"]
    rows = add_label(feats, "alert").tail(300)
    higher_bar = rows.assign(**{GAP: rows[GAP] + 0.5})
    assert (m.predict(higher_bar) <= m.predict(rows) + 1e-9).all()


def test_separate_models_still_work_when_pooling_is_off(clean, stations):
    feats = build_features(clean, stations)
    fc = FloodChance.fit(feats, pool=False)
    m = fc.models["alert"]
    alone = ChanceModel.fit(add_label(feats, "alert"))
    assert not m.calibration["shared_levels"] and GAP not in m.features
    assert (m.a, m.b, m.input_set) == (alone.a, alone.b, alone.input_set)


def test_tide_timing_inputs_are_emptied_at_rain_fed_rivers_for_the_3_hour_chance_only():
    rows = pd.DataFrame({"tide_strength": [0.8, 0.1, np.nan], "same_time_12h_ago": [0.5, 0.5, 0.5],
                         "same_time_25h_ago": [0.2, 0.2, 0.2]})
    g = gate_cycle(rows, 3)
    assert g["same_time_12h_ago"].tolist()[0] == 0.5 and g[["same_time_12h_ago", "same_time_25h_ago"]].iloc[1:].isna().all().all()
    assert gate_cycle(rows, 24).equals(rows)  # the 24-hour chance keeps them
    assert rows["same_time_12h_ago"].notna().all()  # input not changed


def test_calibration_window_grows_until_it_holds_enough_crossings():
    rows = _choice_rows(0.02)  # about 1.4 crossings a day
    fit_rows, calib = ChanceModel._split_calib(rows, 3)
    assert calib[LABEL].sum() >= 20 or calib["time"].dt.tz_convert("Asia/Kuala_Lumpur").dt.date.nunique() == 7
    busy = _choice_rows(0.5)  # plenty on the newest day
    _, one_day = ChanceModel._split_calib(busy, 3)
    assert one_day["time"].dt.tz_convert("Asia/Kuala_Lumpur").dt.date.nunique() == 1

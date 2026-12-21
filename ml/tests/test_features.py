import numpy as np
import pandas as pd
import pytest

from flood_ml.features import (FEATURES, HORIZON_H, JUMPINESS_FEATURES, LINEAR_TREND, NEARBY_FEATURES, TARGET, TIDE, UPSTREAM_FEATURES,
                               build_features, clean_readings, risk_level, storm_rise, tide_strength, validate_stations)
from flood_ml.practice_data import make_practice_readings

ST = [{"id": "A", "normal": 10.0, "alert": 12.0, "warning": 14.0, "danger": 16.0}]


def frame(levels, rain=None, start="2026-01-01T00:00:00Z", sid="A"):
    t = pd.date_range(start, periods=len(levels), freq="h")
    return pd.DataFrame({"station_id": sid, "time": t,
                         "rainfall_mm": rain if rain is not None else [0.0] * len(levels),
                         "river_level_m": levels})


# ML1 cleaning
def test_fault_codes_become_missing():
    c = clean_readings(frame([10, -9999, -9999, -9999, 10.4], rain=[1, -9999, -8888, -1, 2]))
    assert c["river_level_m"].isna().sum() == 1  # 3-hour gap: only 2 hours are filled
    assert c["rainfall_mm"].isna().sum() == 3


def test_short_gaps_filled_long_gaps_left():
    c = clean_readings(frame([10.0, np.nan, np.nan, 10.3]))
    assert np.allclose(c["river_level_m"], [10.0, 10.1, 10.2, 10.3])
    c = clean_readings(frame([10.0, np.nan, np.nan, np.nan, 10.4]))
    assert c["river_level_m"].isna().sum() == 1


def test_missing_hours_are_restored_and_duplicates_removed():
    df = frame([10.0, 10.1, 10.2, 10.3]).drop(index=1)
    df = pd.concat([df, df.iloc[[0]].assign(river_level_m=11.0)])
    c = clean_readings(df)
    assert len(c) == 4
    assert c["river_level_m"].iloc[0] == 11.0  # last duplicate wins


def test_half_hourly_readings_become_hourly():
    t = pd.date_range("2026-01-01T00:00:00Z", periods=4, freq="30min")
    df = pd.DataFrame({"station_id": "A", "time": t, "rainfall_mm": [1, 2, 3, 4], "river_level_m": [10, 10.1, 10.2, 10.3]})
    c = clean_readings(df)
    assert list(c["rainfall_mm"]) == [3, 7]
    assert list(c["river_level_m"]) == [10.1, 10.3]


def test_text_and_empty_input_do_not_crash():
    c = clean_readings(frame(["10.0", "bad", "10.2"]))
    assert c["river_level_m"].iloc[2] == 10.2
    assert len(clean_readings(frame([]))) == 0


# ML15 0.00 m glitches; levels below 0 are kept
def test_isolated_zero_is_a_glitch_but_zero_with_the_tide_and_negatives_are_real():
    t = pd.date_range("2026-11-19T22:00:00Z", periods=5, freq="15min")
    raw = pd.concat([
        pd.DataFrame({"station_id": "A", "time": t, "rainfall_mm": 0.0,
                      "river_level_m": [42.86, 42.86, 0.0, 42.87, 42.86]}),      # glitch
        pd.DataFrame({"station_id": "B", "time": t, "rainfall_mm": 0.0,
                      "river_level_m": [0.11, 0.05, 0.0, -0.04, -0.10]}),        # tide passing 0
        pd.DataFrame({"station_id": "C", "time": t, "rainfall_mm": 0.0,
                      "river_level_m": [-1.77, -1.60, -1.40, -1.20, -1.11]}),    # below 0 all along
    ])
    from flood_ml.features import drop_zero_glitches
    a = drop_zero_glitches(raw[raw.station_id == "A"].set_index("time")["river_level_m"])
    assert a.isna().sum() == 1 and np.isnan(a.iloc[2])
    b = drop_zero_glitches(raw[raw.station_id == "B"].set_index("time")["river_level_m"])
    assert b.iloc[2] == 0.0
    c = clean_readings(raw)
    assert (c[c.station_id == "C"]["river_level_m"] < 0).all()
    # hourly: A's 22:00 hour ends at 22:45 = 42.86, and no hour is pulled to 0
    assert c[c.station_id == "A"]["river_level_m"].min() > 42


def test_small_v_shaped_spike_to_zero_is_a_glitch_but_a_flat_low_tide_is_not():
    from flood_ml.features import drop_zero_glitches
    t = pd.to_datetime(["2026-11-22T16:10:00Z", "2026-11-22T16:25:00Z", "2026-11-22T16:40:00Z"])
    assert np.isnan(drop_zero_glitches(pd.Series([0.21, 0.0, 0.20], index=t)).iloc[1])
    assert drop_zero_glitches(pd.Series([0.05, 0.0, 0.06], index=t)).iloc[1] == 0.0  # low tide, near 0
    assert drop_zero_glitches(pd.Series([0.11, 0.0, -0.10], index=t)).iloc[1] == 0.0  # crossing 0
    hours = pd.to_datetime(["2026-11-22T14:00:00Z", "2026-11-22T16:00:00Z", "2026-11-22T18:00:00Z"])
    assert drop_zero_glitches(pd.Series([0.25, 0.0, 0.28], index=hours)).iloc[1] == 0.0  # slow real low tide


def every_15_min(values, start="2026-11-26T08:00:00Z"):
    return pd.Series(values, index=pd.date_range(start, periods=len(values), freq="15min"), dtype=float)


def test_isolated_spike_is_removed():
    from flood_ml.features import drop_spikes
    # BGBK0001L, 26 Nov 2026: 32.77 -> 15.97 -> 32.74 in 30 minutes
    level, removed, suspect = drop_spikes(every_15_min([32.78, 32.77, 15.97, 32.74, 32.75]))
    assert np.isnan(level.iloc[2]) and removed == 1 and suspect == 0
    assert level.drop(level.index[2]).notna().all()
    # upward too (BPTL0002L-style), and a spike at the very end cannot be judged, so it stays
    level, removed, _ = drop_spikes(every_15_min([17.01, 17.01, 10.14, 17.01, 17.0, 10.2]))
    assert np.isnan(level.iloc[2]) and removed == 1 and level.iloc[5] == 10.2


def test_heavy_rain_rise_is_kept():
    from flood_ml.features import drop_spikes
    # BHLT0059L, Kajang, 26 Nov 2026 during 37 mm of rain: +2.5 m in an hour, slow fall after
    kajang = [18.46, 18.46, 18.49, 18.9, 19.63, 20.3, 20.96, 21.2, 21.4, 21.35, 21.3, 21.2, 21.06]
    level, removed, suspect = drop_spikes(every_15_min(kajang))
    assert removed == 0 and suspect == 0 and level.equals(every_15_min(kajang))
    # one-reading jump of 1.7 m that stays (BHLT0005): kept
    level, removed, _ = drop_spikes(every_15_min([22.41, 22.42, 24.13, 25.01, 25.02]))
    assert removed == 0 and level.notna().all()


def test_step_that_stays_is_kept_and_small_blip_is_only_suspect():
    from flood_ml.features import drop_spikes
    # tide gate (BKLG0043): 1.64 -> 2.26 and stays
    _, removed, suspect = drop_spikes(every_15_min([1.73, 1.64, 2.26, 2.29, 2.26]))
    assert removed == 0 and suspect == 0
    # 0.34 m blip that comes back (BPTL0009L): kept, counted as suspect
    level, removed, suspect = drop_spikes(every_15_min([36.5, 36.48, 36.14, 36.47, 36.49]))
    assert removed == 0 and suspect == 1 and level.notna().all()
    # does not come back (neighbours 0.4 m apart): not a spike
    _, removed, _ = drop_spikes(every_15_min([10.0, 10.0, 12.0, 10.4, 10.4]))
    assert removed == 0
    # neighbours too far apart in time (an hour each side): not judged, kept
    t = pd.to_datetime(["2026-11-26T08:00Z", "2026-11-26T09:00Z", "2026-11-26T10:00Z"])
    _, removed, _ = drop_spikes(pd.Series([32.77, 15.97, 32.74], index=t))
    assert removed == 0


def test_cleaning_never_changes_the_raw_readings_and_reports_counts():
    t = pd.date_range("2026-11-26T08:00:00Z", periods=8, freq="15min")
    raw = pd.DataFrame({"station_id": "A", "time": t, "rainfall_mm": 0.0,
                        "river_level_m": [10.0, 10.0, 10.0, 6.0, 10.0, 10.0, 10.0, 10.0]})
    before = raw.copy(deep=True)
    c = clean_readings(raw)
    pd.testing.assert_frame_equal(raw, before)  # the original data is kept as it was
    assert c.attrs["spikes"]["removed"] == 1 and c.attrs["spikes"]["removed_by_station"] == {"A": 1}
    assert (c["river_level_m"] == 10.0).all()  # 08:00 hour ends on 10.0, not the 6.0 spike


def test_zero_with_nothing_near_it_is_kept():
    from flood_ml.features import drop_zero_glitches
    s = pd.Series([5.0, 0.0], index=pd.to_datetime(["2026-11-19T10:00:00Z", "2026-11-19T22:00:00Z"]))
    assert drop_zero_glitches(s).iloc[1] == 0.0


# ML2 features and target
def test_feature_values():
    c = clean_readings(frame([10.0, 10.5, 11.0, 12.0, 12.5, 13.0], rain=[1, 2, 3, 4, 5, 6]))
    f = build_features(c, ST)
    r = f.iloc[3]
    assert r["level_above_normal"] == 2.0
    assert r["level_change_1h"] == 1.0
    assert r["level_change_2h"] == 1.5  # 12.0 - 10.5
    assert r["level_change_3h"] == 2.0
    assert r["rain_sum_1h"] == 4
    assert r["rain_sum_3h"] == 9
    assert np.isnan(r["rain_sum_6h"])  # not enough history yet
    assert f.iloc[5]["rain_sum_6h"] == 21


# ML14 "same time one cycle ago" inputs (tide)
def test_same_time_inputs_repeat_what_the_river_did_one_cycle_ago():
    hours = np.arange(150)
    levels = list(1.5 + 0.8 * np.sin(2 * np.pi * hours / 12.42))  # an M2-like tide
    f = build_features(clean_readings(frame(levels)), ST)
    lv = np.array(levels)
    t = 100
    assert np.isclose(f["same_time_12h_ago"].iloc[t], lv[t - 9] - lv[t - 12])
    assert np.isclose(f["same_time_25h_ago"].iloc[t], lv[t - 22] - lv[t - 25])


def test_target_is_change_three_hours_ahead():
    f = build_features(clean_readings(frame([10.0, 10.5, 11.0, 12.0, 12.5, 13.0])), ST)
    assert HORIZON_H == 3
    assert f[TARGET].iloc[0] == 2.0
    assert f[TARGET].iloc[2] == 2.0
    assert f[TARGET].iloc[3:].isna().all()  # future unknown


def test_level_history_every_3_hours_and_next_hour_target():
    from flood_ml.features import LEVEL_HISTORY_24H, LEVEL_HISTORY_36H, TARGET_1H
    levels = [10.0 + 0.1 * i for i in range(40)]
    f = build_features(clean_readings(frame(levels)), ST)
    assert LEVEL_HISTORY_24H[0] == "level_change_6h" and LEVEL_HISTORY_24H[-1] == "level_change_24h"
    assert LEVEL_HISTORY_36H[-1] == "level_change_36h" and len(LEVEL_HISTORY_36H) == 11
    assert np.isclose(f["level_change_6h"].iloc[10], 0.6)
    assert np.isclose(f["level_change_36h"].iloc[36], 3.6)
    assert np.isnan(f["level_change_36h"].iloc[35])  # not enough history yet
    assert np.isclose(f[TARGET_1H].iloc[0], 0.1) and np.isnan(f[TARGET_1H].iloc[-1])


def test_no_leakage_future_changes_do_not_alter_features():
    levels = list(np.linspace(10, 12, 40))
    a = build_features(clean_readings(frame(levels, rain=[1.0] * 40)), ST)
    changed = levels[:30] + [99.0] * 10
    b = build_features(clean_readings(frame(changed, rain=[1.0] * 30 + [50.0] * 10)), ST)
    pd.testing.assert_frame_equal(a[FEATURES].iloc[:30], b[FEATURES].iloc[:30])


def storms(rise_m, hours=200, every=24):
    """5 mm/h rain for 3 h every `every` hours, then a rise of `rise_m` that falls back."""
    rain, level = [0.0] * hours, [10.0] * hours
    for start in range(10, hours - 8, every):
        for i in range(3):
            rain[start + i] = 5.0
        for i, frac in enumerate((1 / 3, 2 / 3, 1.0, 2 / 3, 1 / 3)):
            level[start + 3 + i] = 10.0 + rise_m * frac
    return frame(level, rain=rain)


def test_fast_river_is_jumpier_than_slow_river():
    fast = build_features(clean_readings(storms(1.2)), ST).iloc[-1]
    slow = build_features(clean_readings(storms(0.1)), ST).iloc[-1]
    assert fast["rain_response"] > slow["rain_response"] > 0
    assert fast["flashiness"] > slow["flashiness"] > 0
    # heavy-rain hours see rises of 0.8, 1.2 and 0.4 m in the 3 h after; median 0.8 m of a 6 m gap
    assert fast["rain_response"] == pytest.approx(0.8 / 6.0)


def test_jumpiness_is_empty_with_too_little_history():
    f = build_features(clean_readings(storms(1.0, hours=40)), ST)
    assert f["flashiness"].iloc[:71].isna().all()  # needs 72 hourly changes
    assert f["rain_response"].isna().all()  # one storm (3 heavy-rain hours) is not enough
    dry = build_features(clean_readings(frame([10.0] * 100)), ST)
    assert dry["rain_response"].isna().all() and dry["flashiness"].notna().iloc[-1]


def test_jumpiness_does_not_see_the_future():
    base = storms(1.0)
    a = build_features(clean_readings(base), ST)
    changed = base.copy()
    changed.loc[150:, "river_level_m"] = 30.0
    changed.loc[150:, "rainfall_mm"] = 50.0
    b = build_features(clean_readings(changed), ST)
    pd.testing.assert_frame_equal(a[JUMPINESS_FEATURES].iloc[:150], b[JUMPINESS_FEATURES].iloc[:150])


def near_far(rain_near, rain_far, rain_own=None):
    """Station A, a gauge 10 km north and a gauge 20 km north."""
    st = [dict(ST[0], lat=3.0, lon=101.5), dict(ST[0], id="NEAR", lat=3.0 + 10 / 111.2, lon=101.5),
          dict(ST[0], id="FAR", lat=3.0 + 20 / 111.2, lon=101.5)]
    n = len(rain_near)
    raw = pd.concat([frame([10.0] * n, rain=rain_own or [0.0] * n),
                     frame([10.0] * n, rain=rain_near, sid="NEAR"), frame([10.0] * n, rain=rain_far, sid="FAR")])
    f = build_features(clean_readings(raw), st)
    return f[f["station_id"] == "A"].reset_index(drop=True)


def test_rain_nearby_counts_gauges_within_15_km_only():
    f = near_far([0, 0, 0, 30, 0, 0], [0, 0, 0, 80, 0, 0], rain_own=[0, 0, 0, 5, 0, 0])
    assert f["near_rain_max_1h"].tolist()[3] == 30  # own 5 mm and the 20 km gauge's 80 mm are left out
    assert f["near_rain_max_3h"].tolist()[5] == 30 and f["near_rain_mean_3h"].tolist()[5] == 30
    assert f["near_rain_max_3h"].isna().tolist()[:2] == [True, True]  # a 3 h sum needs 3 hours


def test_rain_nearby_does_not_see_the_future():
    base = near_far([0.0] * 8, [0.0] * 8)
    later = near_far([0.0] * 5 + [50.0] * 3, [0.0] * 8)
    pd.testing.assert_frame_equal(base[NEARBY_FEATURES].iloc[:5], later[NEARBY_FEATURES].iloc[:5])


def test_station_without_location_or_neighbours_has_empty_rain_nearby():
    f = build_features(clean_readings(frame([10.0] * 6)), [dict(ST[0], lat=3.0, lon=101.5)])
    assert f[NEARBY_FEATURES].isna().all().all()
    assert build_features(clean_readings(frame([10.0] * 6)), ST)[NEARBY_FEATURES].isna().all().all()


def test_stations_do_not_mix():
    two = pd.concat([frame([10.0, 10.1, 10.2, 10.3]), frame([50.0, 50.0, 50.0, 50.0], sid="B")])
    st = ST + [{"id": "B", "normal": 49.0, "alert": 51.0, "warning": 52.0, "danger": 53.0}]
    f = build_features(clean_readings(two), st)
    b = f[f["station_id"] == "B"]
    assert np.isnan(b["level_change_1h"].iloc[0])  # no value borrowed from station A
    assert (b["level_above_normal"] == 1.0).all()


def test_unknown_station_is_skipped():
    assert len(build_features(clean_readings(frame([1.0, 2.0], sid="ZZZ")), ST)) == 0


def test_risk_level_boundaries():
    s = ST[0]
    assert [risk_level(v, s) for v in (11.99, 12, 13.99, 14, 15.99, 16)] == [0, 1, 1, 2, 2, 3]


# ML3 practice data
def test_practice_data_is_repeatable_and_has_events(stations):
    end = pd.Timestamp("2026-11-17T03:00:00Z")
    a = make_practice_readings(stations, end=end, days=30)
    b = make_practice_readings(stations, end=end, days=30)
    pd.testing.assert_frame_equal(a, b)
    assert a["time"].max() == end
    assert (a["river_level_m"] == -9999).any()
    assert set(a["station_id"]) == {s["id"] for s in stations}


# ML7 upstream inputs
UP = [
    {"id": "DOWN", "normal": 10.0, "alert": 12.0, "warning": 14.0, "danger": 16.0, "upstream": ["U1", "U2"]},
    {"id": "U1", "normal": 5.0, "alert": 6.0, "warning": 7.0, "danger": 8.0},
    {"id": "U2", "normal": 5.0, "alert": 6.0, "warning": 7.0, "danger": 8.0},
]


def three(down, u1, u2, rain_u1=None, rain_u2=None):
    return clean_readings(pd.concat([
        frame(down, sid="DOWN"),
        frame(u1, rain=rain_u1, sid="U1"),
        frame(u2, rain=rain_u2, sid="U2"),
    ]))


def test_upstream_features_are_the_average_of_upstream_stations():
    n = 8
    f = build_features(three([10.0] * n, list(np.arange(n) * 0.1 + 5), list(np.arange(n) * 0.3 + 5),
                             rain_u1=[2.0] * n, rain_u2=[4.0] * n), UP)
    d = f[f["station_id"] == "DOWN"].iloc[6]
    assert np.isclose(d["up_level_change_1h"], 0.2)  # mean of 0.1 and 0.3
    assert np.isclose(d["up_level_change_3h"], 0.6)
    assert np.isclose(d["up_rain_sum_3h"], 9.0)  # mean of 6 and 12
    assert np.isclose(d["up_rain_sum_6h"], 18.0)


def test_station_without_upstream_has_empty_upstream_features():
    f = build_features(three([10.0] * 8, [5.0] * 8, [5.0] * 8), UP)
    assert f[f["station_id"] == "U1"][UPSTREAM_FEATURES].isna().all().all()


def test_missing_upstream_station_uses_the_other_one():
    c = clean_readings(pd.concat([frame([10.0] * 8, sid="DOWN"), frame(list(np.arange(8) * 0.1 + 5), sid="U1")]))
    d = build_features(c, UP)
    d = d[d["station_id"] == "DOWN"].iloc[6]
    assert np.isclose(d["up_level_change_1h"], 0.1)


def test_no_leakage_from_future_upstream_readings():
    n = 40
    base = list(np.linspace(5, 6, n))
    a = build_features(three([10.0] * n, base, base, [1.0] * n, [1.0] * n), UP)
    later = base[:30] + [99.0] * 10
    b = build_features(three([10.0] * n, later, later, [1.0] * 30 + [80.0] * 10, [1.0] * n), UP)
    a, b = a[a["station_id"] == "DOWN"], b[b["station_id"] == "DOWN"]
    pd.testing.assert_frame_equal(a[FEATURES].iloc[:30].reset_index(drop=True),
                                  b[FEATURES].iloc[:30].reset_index(drop=True))


def test_bad_station_files_are_rejected():
    with pytest.raises(ValueError, match="itself"):
        validate_stations([{**ST[0], "upstream": ["A"]}])
    with pytest.raises(ValueError, match="not in the file"):
        validate_stations([{**ST[0], "upstream": ["NOPE"]}])
    with pytest.raises(ValueError, match="twice"):
        validate_stations(ST + ST)
    with pytest.raises(ValueError, match="order"):
        validate_stations([{**ST[0], "alert": 9.0}])
    validate_stations(UP)


def test_station_files_in_the_project_are_valid():
    from pathlib import Path
    root = Path(__file__).resolve().parent.parent
    files = {name: __import__("json").loads((root / name).read_text(encoding="utf-8"))
             for name in ("stations.json", "stations_klang.json", "stations_training.json")}
    for stations in files.values():
        validate_stations(stations)
    assert files["stations_training.json"][:3] == files["stations_klang.json"]


# ML8 straight-line baseline (the existing FloodWatch app's method)
def test_straight_line_continues_a_steady_rise():
    f = build_features(clean_readings(frame([10.0, 10.1, 10.2, 10.3, 10.4, 10.5])), ST)
    assert np.isnan(f[LINEAR_TREND].iloc[2])  # fewer than 4 readings so far
    assert np.isclose(f[LINEAR_TREND].iloc[3], 0.3)  # 0.1 m/h for 3 more hours
    assert np.isclose(f[LINEAR_TREND].iloc[5], 0.3)


def test_straight_line_ignores_tiny_changes():
    f = build_features(clean_readings(frame([10.0, 10.01, 10.02, 10.03])), ST)
    assert f[LINEAR_TREND].iloc[3] == 0.0  # 0.01 m/h is below 0.02 m/h


def test_straight_line_is_not_a_model_input():
    assert LINEAR_TREND not in FEATURES


def test_tide_strength_is_high_for_a_tidal_river_and_low_for_a_rain_river():
    t = np.arange(400)
    tidal = pd.Series(10 + np.cos(2 * np.pi * t / 12.42) + 0.3 * np.cos(2 * np.pi * t / 23.93))
    rainy = pd.Series(10 + np.where((t % 97) < 20, (t % 97) * 0.05, 0.0))
    assert tide_strength(tidal).iloc[-1] > 0.95
    assert tide_strength(rainy).iloc[-1] < 0.3
    assert tide_strength(tidal).iloc[:71].isna().all()  # needs 72 hours


def test_tide_strength_does_not_see_the_future():
    t = np.arange(300)
    base = pd.Series(10 + np.cos(2 * np.pi * t / 12.42))
    later = base.copy()
    later.iloc[200:] = 20.0
    assert tide_strength(base).iloc[:200].equals(tide_strength(later).iloc[:200])


def _storms(rise_m, hours=200, every=40):
    rain, level = np.zeros(hours), np.full(hours, 10.0)
    for start in range(10, hours - 16, every):
        rain[start:start + 3] = 10.0  # 30 mm in 3 h
        level[start + 2:start + 6] += rise_m * np.array([0.5, 1.0, 0.7, 0.3])
    r3 = pd.Series(rain).rolling(3).sum()
    return pd.Series(level), r3


def test_storm_rise_is_bigger_for_a_river_that_rises_more():
    big = storm_rise(*_storms(1.2), span=6.0)
    small = storm_rise(*_storms(0.3), span=6.0)
    assert big.iloc[-1] == pytest.approx(1.2 / 6.0) and small.iloc[-1] == pytest.approx(0.3 / 6.0)


def test_storm_rise_waits_for_two_storms_and_never_sees_the_future():
    level, r3 = _storms(1.0)
    v = storm_rise(level, r3, 6.0)
    assert v.iloc[:12 + 40 + 11].isna().all()  # second storm (hour 52) is known at hour 64
    changed = level.copy()
    changed.iloc[150:] += 5.0
    assert v.iloc[:150].equals(storm_rise(changed, r3, 6.0).iloc[:150])

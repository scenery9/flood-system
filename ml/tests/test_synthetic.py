import numpy as np
import pandas as pd
import pytest

from flood_ml.synthetic import MAX_SCALE, MARGIN_M, find_donor_storms, make_scaled_storms, with_synthetic

ST = [{"id": "A", "normal": 10.0, "alert": 12.0, "warning": 13.0, "danger": 14.0, "lat": 3.0, "lon": 101.5},
      {"id": "G", "normal": 5.0, "alert": 6.0, "warning": 7.0, "danger": 8.0, "lat": 3.0 + 5 / 111.2, "lon": 101.5},
      {"id": "FAR", "normal": 5.0, "alert": 6.0, "warning": 7.0, "danger": 8.0, "lat": 3.5, "lon": 101.5}]
T = pd.date_range("2026-11-01T00:00Z", periods=200, freq="h")


def readings(peak=13.2, tide=0.0):
    """River A climbs to `peak` after 30 mm of rain at hours 100-102, gauges G (5 km) and FAR also get rain."""
    level = np.full(200, 10.0) + tide * np.cos(2 * np.pi * np.arange(200) / 12.42)
    level[103:113] += (peak - 10.0) * np.array([0.3, 0.6, 0.9, 1.0, 0.8, 0.6, 0.4, 0.2, 0.1, 0.05])
    rain = np.zeros(200)
    rain[100:103] = 10.0
    return pd.concat([pd.DataFrame({"station_id": sid, "time": T, "rainfall_mm": rain,
                                    "river_level_m": level if sid == "A" else 5.0}) for sid in ("A", "G", "FAR")],
                     ignore_index=True)


def test_scaled_storm_just_passes_danger_and_scales_rain_by_the_same_factor():
    clean = readings()
    syn = make_scaled_storms(clean, ST)
    [flood] = syn.attrs["floods"]
    assert flood["station_id"] == "A" and 1.0 < flood["factor"] <= MAX_SCALE
    a = with_synthetic(clean, syn).query("station_id == 'A'")["river_level_m"]
    assert a.max() == pytest.approx(ST[0]["danger"] + MARGIN_M)
    rain = syn[syn["rainfall_mm"] > 0].groupby("station_id")["rainfall_mm"].max()
    assert set(rain.index) == {"A", "G"}  # FAR is over 15 km away
    assert rain["G"] == pytest.approx(10.0 * flood["factor"])
    assert (syn["synthetic"] == 1).all()


def test_real_readings_are_never_changed():
    clean = readings()
    before = clean.copy()
    with_synthetic(clean, make_scaled_storms(clean, ST))
    pd.testing.assert_frame_equal(clean, before)


def test_storms_needing_too_big_a_factor_or_already_at_danger_are_skipped():
    assert not find_donor_storms(readings(peak=12.5), ST)  # needs (14.05 - 10) / 2.5 = 1.6, over 1.5
    assert not find_donor_storms(readings(peak=14.5), ST)  # a real Danger flood, nothing to make


def test_no_made_up_flood_touches_excluded_hours():
    clean = readings()
    hidden = [(T[95], T[110])]
    assert make_scaled_storms(clean, ST, exclude=hidden).empty
    syn = make_scaled_storms(clean, ST, exclude=[(T[150], T[199])])
    assert not syn.empty and (syn["time"] < T[150]).all()


def test_tidal_rivers_are_never_used():
    assert not find_donor_storms(readings(tide=0.8), ST)


def test_synthetic_rows_replace_real_rows_without_adding_hours():
    clean = readings()
    mixed = with_synthetic(clean, make_scaled_storms(clean, ST))
    assert len(mixed) == len(clean)
    assert not mixed.duplicated(["station_id", "time"]).any()

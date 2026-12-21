import pandas as pd

from flood_ml.flash import fast_rise, feed_gap, outside_windows, prepare, watch

ST = [{"id": "R", "normal": 1.0, "alert": 3.0, "warning": 3.5, "danger": 4.0, "lat": 3.0, "lon": 101.5},
      {"id": "NEAR", "lat": 3.05, "lon": 101.5},   # about 5.6 km
      {"id": "FAR", "lat": 3.2, "lon": 101.5}]     # about 22 km


def _raw(levels, rain_near=0.0, rain_far=0.0, rain_here=None):
    t = pd.date_range("2026-11-01", periods=len(levels), freq="15min", tz="UTC")
    rows = [{"station_id": "R", "time": ti, "river_level_m": lv, "rainfall_mm": rain_here} for ti, lv in zip(t, levels)]
    rows += [{"station_id": "NEAR", "time": ti, "river_level_m": None, "rainfall_mm": rain_near} for ti in t]
    rows += [{"station_id": "FAR", "time": ti, "river_level_m": None, "rainfall_mm": rain_far} for ti in t]
    return pd.DataFrame(rows)


RISE = [2.0] * 6 + [2.2, 2.5, 2.8]   # 0.6 m in 30 min = 20% of the gap, above halfway to Alert


# FL1 a fast rise during heavy rain nearby fires the rule
def test_fast_rise_with_rain_fires():
    d = prepare(_raw(RISE, rain_near=30), ST)
    assert fast_rise(d, 0.15, 20).iloc[-1]


# FL2 the same rise with no rain does not
def test_fast_rise_without_rain_is_quiet():
    d = prepare(_raw(RISE), ST)
    assert not fast_rise(d, 0.15, 20).any()


# FL3 a gauge 20 km away is ignored
def test_far_gauge_is_ignored():
    d = prepare(_raw(RISE, rain_far=80), ST)
    assert not fast_rise(d, 0.15, 20).any() and not watch(d, 30).any()


# FL4 only past readings are used: a later jump does not change earlier rows
def test_only_past_readings():
    a = prepare(_raw([2.0] * 9, rain_near=30), ST)
    b = prepare(_raw([2.0] * 8 + [3.5], rain_near=30), ST)
    pd.testing.assert_frame_equal(a.iloc[:-1].reset_index(drop=True), b.iloc[:-1].reset_index(drop=True))


# FL5 the test flood windows never reach the cut-off choice
def test_windows_are_left_out():
    t = pd.Series(pd.to_datetime(["2026-11-24 20:00", "2026-11-25 19:00", "2026-11-26 21:00"], utc=True))
    d = pd.DataFrame({"time": t, "station_id": "X"})
    kept = outside_windows(d, {"f": ("X", "2026-11-24 20:00")})
    assert list(kept["time"]) == [t[2]]


# FL6 the feed-gap warning needs both a fast rise and 30 minutes of silence
def test_feed_gap():
    t = pd.Timestamp("2026-11-24 17:15", tz="UTC")
    assert feed_gap(t, t + pd.Timedelta(minutes=30), True)
    assert not feed_gap(t, t + pd.Timedelta(minutes=20), True)
    assert not feed_gap(t, t + pd.Timedelta(hours=2), False)


# FL7 long steady rain counts its hours and mm, and a dry hour starts a new spell
def test_rain_spell_hours_and_mm():
    from flood_ml.flash import rain_spell
    t = pd.date_range("2026-11-01", periods=10, freq="15min", tz="UTC")
    sp = rain_spell(pd.Series([4.0] * 4 + [0.0] + [8.0] * 5, index=t))
    assert list(sp["spell_h"])[:5] == [0.25, 0.5, 0.75, 1.0, 0.0]
    assert sp["spell_mm"].iloc[3] == 4.0 and sp["spell_mm"].iloc[-1] == 10.0

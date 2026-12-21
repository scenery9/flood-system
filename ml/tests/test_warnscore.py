import pandas as pd

from flood_ml.warnscore import score, totals


def _series(levels):
    t = pd.Series(pd.date_range("2026-11-01", periods=len(levels), freq="h", tz="UTC"))
    return t, pd.Series(levels, dtype=float)


# WS1 a warning 1-3 h before the onset is a hit; a warning with no flood after it is a false alarm
def test_hits_misses_and_false_alarms_are_counted_per_event():
    levels = [1.0] * 10 + [3.0, 3.0] + [1.0] * 20 + [1.0] * 5
    t, level = _series(levels)
    warn = pd.Series(False, index=level.index)
    warn[8] = True        # 2 h before the onset at hour 10: hit
    warn[25] = True       # nothing follows: false alarm
    r = score(t, level, warn, 2.0)
    assert (r["hits"], r["misses"], r["false_alarms"], r["lead_hours"]) == (1, 0, 1, [2.0])
    s = totals([r])
    assert (s["POD"], s["FAR"], s["CSI"]) == (1.0, 0.5, 0.5)


# WS2 a warning issued only once the river is already over the level does not count
def test_late_warning_is_a_miss():
    t, level = _series([1.0] * 10 + [3.0] * 3)
    warn = pd.Series([False] * 10 + [True] * 3)
    r = score(t, level, warn, 2.0)
    assert (r["hits"], r["misses"], r["false_alarms"]) == (0, 1, 0)


# WS3 the 3-hour chance headlines Danger (the main alert); the 24-hour one stays on Warning
def test_three_hour_chance_headlines_danger():
    from flood_ml.probability import FloodChance
    assert FloodChance({}, 3).headline_level == "danger"
    assert FloodChance({}, 24).headline_level == "warning"

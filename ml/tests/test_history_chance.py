import pandas as pd

from flood_ml.features import PEAK_TARGETS
from flood_ml.history_chance import MIN_HOURS, fill_band, table, trend_of, wilson


def test_bands_trends_and_interval():
    assert [fill_band(x) for x in (-0.2, 0.1, 0.3, 0.6, 0.9)] == [0, 1, 2, 3, 4]
    assert fill_band(1.0) is None  # already at the level
    assert (trend_of(0.1), trend_of(-0.1), trend_of(0.0)) == ("rising", "falling", "steady")
    lo, hi = wilson(3, 10)
    assert lo < 0.3 < hi


def test_counts_hours_and_hits_per_band_and_trend():
    rows = []
    for i in range(40):  # 40 rising hours at 80% of the way to Alert: 10 reached it
        rows.append({"station_id": "a", "level_above_normal": 0.8, "level_change_3h": 0.2,
                     PEAK_TARGETS[24]: 0.5 if i < 10 else 0.0,
                     "alert_span_m": 1.0, "warning_span_m": 2.0, "danger_span_m": 3.0})
    rows.append(dict(rows[0], level_above_normal=0.1))  # one hour in band 1: too few
    t = table(pd.DataFrame(rows))
    assert t["alert"][4] == [40, 10, 0, 0, 0, 0, 40, 10]  # all rising
    assert t["alert"][1][0] == 1 < MIN_HOURS  # too few: the app shows no chance from it
    assert t["warning"][2][:2] == [40, 0]  # 0.8 of 2.0 is band 2 of Warning; 1.3 < 2.0, never reached

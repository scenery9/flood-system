import pandas as pd

from flood_ml.plot_predictions import pick_station


def test_timeline_station_is_the_one_that_moved_most_among_well_covered_ones():
    rows = []
    for i in range(10):
        rows += [{"station_id": "calm", "horizon_h": 3, "time": i, "level_m": 1.0 + 0.01 * i},
                 {"station_id": "busy", "horizon_h": 3, "time": i, "level_m": 1.0 + 0.5 * (i % 2)}]
    rows += [{"station_id": "gappy", "horizon_h": 3, "time": i, "level_m": v} for i, v in enumerate((0.0, 9.0))]  # moves most, too few hours
    rows += [{"station_id": "spike", "horizon_h": 3, "time": i, "level_m": 30.0 if i == 4 else 1.0} for i in range(10)]  # one glitch
    rows += [{"station_id": "calm", "horizon_h": 1, "time": 0, "level_m": 50.0}]  # 1 h rows are not counted
    assert pick_station(pd.DataFrame(rows)) == "busy"

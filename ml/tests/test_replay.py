import pandas as pd

from flood_ml.replay import hour_by_hour, judge, splice, train_frozen

from conftest import NOW


# RP1 the replayed window holds the event's readings, shifted; nothing else changes
def test_splice_moves_the_event_and_keeps_everything_else(raw):
    raw = raw.assign(time=pd.to_datetime(raw["time"], utc=True))
    ids = ["JHR-AWAT", "JHR-BULOH"]
    event = NOW - pd.Timedelta(days=20)
    insert = NOW - pd.Timedelta(days=5)
    out = splice(raw, ids, event, 24, insert, 12)
    moved = out[(out.station_id == "JHR-AWAT") & (out.time >= insert - pd.Timedelta(hours=12))
                & (out.time < insert + pd.Timedelta(hours=24))].sort_values("time")
    src = raw[(raw.station_id == "JHR-AWAT") & (raw.time >= event - pd.Timedelta(hours=12))
              & (raw.time < event + pd.Timedelta(hours=24))].sort_values("time")
    assert moved["river_level_m"].tolist() == src["river_level_m"].tolist()
    assert (moved["time"].to_numpy() == (src["time"] + (insert - event)).to_numpy()).all()
    other = lambda d: d[~d.station_id.isin(ids)].sort_values(["station_id", "time"]).reset_index(drop=True)
    pd.testing.assert_frame_equal(other(out), other(raw))


# RP2 frozen model, hour by hour: explanations add up; the pass rule is reported
def test_replay_end_to_end_on_practice_data(raw, stations):
    train_to = NOW - pd.Timedelta(days=6)
    frozen = train_frozen(raw, stations, train_to)
    insert = NOW - pd.Timedelta(days=2)
    scenario = splice(raw, ["JHR-AWAT", "JHR-BULOH"], NOW - pd.Timedelta(days=12), 24, insert, 72)
    df, st = hour_by_hour(frozen, scenario, stations, "JHR-AWAT", insert - pd.Timedelta(hours=6), insert + pd.Timedelta(hours=6))
    assert len(df) > 0
    assert df["additivity_error_m"].max() < 0.002  # factors are rounded to 0.1 mm
    assert df["level_reasons_for"].str.len().max() > 0
    r = judge(df, st)
    assert set(r) >= {"passed", "first_flag_at", "flood_at", "lead_hours", "false_flags"}

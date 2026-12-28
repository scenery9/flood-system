import pandas as pd

from jps_logger import flood_labels as fl

ST = [{"id": "A", "name": "MERU", "state": "Pahang", "district": "KUANTAN", "lat": 3.80, "lon": 103.30,
       "normal": 1.0, "alert": 2.0, "warning": 2.5, "danger": 3.0}]


def readings(day, level, n=60):
    at = pd.date_range(f"{day}T16:00:00Z", periods=n, freq="15min")
    return pd.DataFrame({"station_code": "A", "observed_at": at.strftime("%Y-%m-%dT%H:%M:%SZ"), "level_m": level})


def report(at, lat=3.81, district="KUANTAN"):
    return ("JKM", pd.Timestamp(at), lat, 103.30, district, "SK Meru (40 people)")


def label(df, reports=(), news=()):
    df = fl.usable(df, ST)
    return fl.label_rises(fl.rises(df), ST, reports, news), fl.quiet_days(df, ST, reports, news)


def test_a_high_river_is_a_flood_only_with_a_report_near_it_in_time():
    high = readings("2026-12-26", 3.1)  # 26 Dec 16:00 to 27 Dec 06:45 UTC
    rise = label(high, [report("2026-12-28T06:00:00Z")])[0][0]
    assert rise[0] == fl.FLOOD and rise[8] == "danger" and rise[9] == "JKM"
    assert label(high, [report("2026-12-30T06:00:00Z")])[0][0][0] == fl.UNKNOWN  # over 48 hours later
    assert label(high, [report("2026-12-26T02:00:00Z")])[0][0][0] == fl.UNKNOWN  # over 12 hours before
    assert label(high, [report("2026-12-28T06:00:00Z", lat=3.90)])[0][0][0] == fl.UNKNOWN  # 11 km away


def test_a_high_river_without_a_report_is_never_called_no_flood():
    rises, quiet = label(readings("2026-12-26", 2.6))
    assert [r[0] for r in rises] == [fl.UNKNOWN] and rises[0][8] == "warning" and quiet == []


def test_confirmed_news_counts_for_its_own_station():
    at = pd.Timestamp("2026-12-26T17:00:00Z")
    high = readings("2026-12-26", 3.1)
    assert label(high, news=[("A", at, 2.0, "https://x")])[0][0][9] == "News"
    assert label(high, news=[("B", at, 2.0, "https://x")])[0][0][0] == fl.UNKNOWN


def test_a_quiet_day_needs_a_low_river_enough_readings_and_no_report_in_the_district():
    assert [r[0] for r in label(readings("2026-12-26", 1.2))[1]] == [fl.NO_FLOOD]
    assert label(readings("2026-12-26", 1.2, 20))[1] == []
    assert label(readings("2026-12-26", 2.2))[1] == []  # Alert, so left out
    assert label(readings("2026-12-26", 1.2), [report("2026-12-28T01:00:00Z", lat=4.5)])[1] == []


def test_a_new_rise_starts_after_a_day_below_warning():
    df = pd.concat([readings("2026-12-20", 2.6, 4), readings("2026-12-21", 2.6, 4), readings("2026-12-24", 3.2, 4)])
    got = fl.rises(fl.usable(df, ST))
    assert got["peak_m"].tolist() == [2.6, 3.2]


def test_only_news_marked_yes_is_used(tmp_path):
    (tmp_path / "news").mkdir()
    (tmp_path / "news" / "matches.csv").write_text(
        "station_code,danger_at,distance_km,url,confirmed\n1,2026-12-26 20:00,1.0,u1,yes\n1,2026-12-26 20:00,1.0,u2,not used\n1,2026-12-26 20:00,1.0,u3,\n")
    assert [r[3] for r in fl.read_news(tmp_path)] == ["u1"]

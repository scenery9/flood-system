from jps_logger.flood_count import crossings, report, waves


def st(code, state, danger=5.0):
    return {"station_code": code, "state": state, "wl_normal": 1.0, "wl_alert": 3.0, "wl_warning": 4.0,
            "wl_danger": danger}


def lv(code, t, v):
    return {"station_code": code, "observed_at": t, "level_m": v}


def test_a_crossing_is_counted_once_and_only_from_below():
    levels = [lv("A", "2026-12-26T00:00:00Z", 4.5), lv("A", "2026-12-26T00:15:00Z", 5.2),
              lv("A", "2026-12-26T00:30:00Z", 5.4), lv("B", "2026-12-26T00:00:00Z", 6.0)]
    out = crossings(levels, [st("A", "Johor"), st("B", "Johor")])
    assert list(out["station_code"]) == ["A"]


def test_a_reading_after_a_long_gap_is_not_a_crossing():
    levels = [lv("A", "2026-12-26T00:00:00Z", 4.5), lv("A", "2026-12-26T06:00:00Z", 5.2)]
    assert crossings(levels, [st("A", "Johor")]).empty


def test_stations_with_unset_levels_are_left_out():
    levels = [lv("A", "2026-12-26T00:00:00Z", 4.5), lv("A", "2026-12-26T00:15:00Z", 5.2)]
    assert crossings(levels, [st("A", "Johor", danger=0)]).empty


def test_waves_split_on_a_two_day_gap_and_by_state():
    stations = [st("A", "Johor"), st("B", "Johor"), st("C", "Pahang")]
    levels = []
    for code, day in (("A", "26"), ("B", "26"), ("A", "29"), ("C", "26")):
        levels += [lv(code, f"2026-12-{day}T00:00:00Z", 4.5), lv(code, f"2026-12-{day}T00:15:00Z", 5.5),
                   lv(code, f"2026-12-{day}T03:00:00Z", 4.5)]
    w = waves(crossings(levels, stations), stations)
    assert w["wave"].nunique() == 3


def test_report_says_when_there_is_enough_to_train():
    stations = [st(f"S{i}", "Kelantan") for i in range(25)]
    levels = []
    for day in ("20", "23", "26"):
        for i in range(25):
            levels += [lv(f"S{i}", f"2026-12-{day}T00:00:00Z", 3.5), lv(f"S{i}", f"2026-12-{day}T00:15:00Z", 5.5),
                       lv(f"S{i}", f"2026-12-{day}T03:00:00Z", 4.5)]
    lines, ready = report(levels, stations)
    assert ready and lines[0] == "Kelantan: 75 Warning crossings, 75 Danger crossings in 3 wave(s)"
    lines, ready = report(levels[:150], stations)
    assert not ready and lines[-1].endswith("keep logging")

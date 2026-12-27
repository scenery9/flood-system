import json
from datetime import date

import pytest

from jps_logger import station_list as sl


def row(code, normal=1.0, alert=2.0, warning=2.5, danger=3.0, **k):
    return {"station_code": code, "name": code, "state": "Selangor", "lat": 3.1, "lon": 101.5,
            "wl_normal": normal, "wl_alert": alert, "wl_warning": warning, "wl_danger": danger} | k


def st(code, **k):
    return {"id": code, "name": code, "state": "Selangor", "normal": 1, "alert": 2, "warning": 2.5, "danger": 3} | k


def ok(n=900, range_=0.5, median=1.3):
    return {"n": n, "range": range_, "median": median}


# LG-list automatic AI station list
def test_good_station_is_added_and_others_get_a_reason():
    rows = [row("GOOD"), row("FEW"), row("STUCK"), row("ORDER", normal=2.2), row("HIGH"), row("SILENT"),
            row("RAINONLY", danger=None), row("NOPLACE", lat=None), row("bad id;rm")]
    stats = {"GOOD": ok(), "FEW": ok(n=299), "STUCK": ok(range_=0.001), "ORDER": ok(), "HIGH": ok(median=2.1),
             "RAINONLY": ok(), "NOPLACE": ok(), "bad id;rm": ok(), "OLD": ok()}
    stations, reasons, added, removed = sl.update([st("OLD")], rows, stats)
    assert [s["id"] for s in stations] == ["OLD", "GOOD"] and [s["id"] for s in added] == ["GOOD"]
    assert removed == []
    assert reasons == {"FEW": "few_readings", "HIGH": "wrong_flood_levels", "ORDER": "wrong_flood_levels",
                       "STUCK": "stuck_sensor"}


def test_station_with_gaps_or_long_high_water_stays():
    listed = [st("GAPS"), st("FLOOD"), st("EDGE")]
    stats = {"GAPS": ok(n=212), "FLOOD": ok(median=2.9), "EDGE": ok(n=100, range_=0.0)}
    assert sl.update(listed, [], stats)[0] == listed


def test_silent_or_stuck_station_is_removed_but_protected_ones_stay():
    listed = [st("KLANG"), st("UP", upstream=["X"]), st("SILENT"), st("STUCK"), st("OK")]
    stats = {"STUCK": ok(range_=0.0), "OK": ok()}
    stations, reasons, _, removed = sl.update(listed, [], stats, protected={"KLANG"})
    assert [s["id"] for s in stations] == ["KLANG", "UP", "OK"]
    assert [(s["id"], r) for s, r in removed] == [("SILENT", "few_readings"), ("STUCK", "stuck_sensor")]
    assert reasons == {"STUCK": "stuck_sensor"}  # a silent one already shows as waiting for JPS


def test_ten_removals_pass_and_eleven_change_nothing():
    listed = [st(f"S{i:03}") for i in range(11)] + [st("OK")]
    assert len(sl.update(listed[1:], [], {"OK": ok()})[3]) == 10
    with pytest.raises(ValueError, match="nothing was changed"):
        sl.update(listed, [], {"OK": ok()})


def test_removed_station_returns_once_it_reads_well_again():
    stations = sl.update([], [row("BACK")], {"BACK": ok(n=300)})[0]
    assert [s["id"] for s in stations] == ["BACK"]


def test_window_is_the_last_14_finished_malaysian_days():
    r = lambda t, v=1.0: {"station_code": "A", "observed_at": t, "level_m": v}
    levels = [r("2026-12-12T15:59:00Z", 9), r("2026-12-12T16:00:00Z"), r("2026-12-12T16:00:00Z"),
              r("2026-12-26T15:59:00Z", 2.0), r("2026-12-26T16:00:00Z", 9), r("2026-12-20T00:00:00Z", None)]
    s = sl.window_stats(levels, date(2026, 12, 27))["A"]
    assert s["n"] == 2 and s["median"] == 1.5
    assert sl.window_stats([], date(2026, 12, 27)) == {}


def test_message_cannot_ping_people_or_add_lines():
    text = sl.message([st("A1", name="Sg.\n@someone #12")], [(st("B2"), "stuck_sensor")])
    assert text.splitlines() == ["Update AI station list (1 added, 1 removed)", "", "Added A1 Sg. someone 12",
                                 "Removed B2 B2, stuck sensor"]


def test_main_writes_files_and_leaves_them_alone_past_the_limit(tmp_path, monkeypatch, capsys):
    import jps_logger.store as store
    monkeypatch.setattr(store, "Store", lambda: type("S", (), {"select": lambda self, t, p: [row("NEW")]})())
    monkeypatch.setattr(sl, "read_archive", lambda root, since: ([], []))
    monkeypatch.setattr(sl, "window_stats", lambda levels, today: {"NEW": ok(), "OK": ok()})
    (tmp_path / "stations_klang.json").write_text("[]")
    msg = tmp_path / "m.txt"
    monkeypatch.setattr("sys.argv", ["x", "--ml", str(tmp_path), "--message", str(msg)])
    f = tmp_path / "stations_training.json"
    f.write_text(json.dumps([st("OK")]))
    sl.main()
    assert [s["id"] for s in json.loads(f.read_text())] == ["OK", "NEW"] and "Added NEW" in msg.read_text()
    msg.unlink()
    f.write_text(before := json.dumps([st(f"S{i:03}") for i in range(11)]))
    sl.main()
    assert f.read_text() == before and not msg.exists() and "::warning::" in capsys.readouterr().out

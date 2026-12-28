import json
import zipfile
from datetime import datetime, timezone

import pandas as pd

from jps_logger import archive, collect, export, jkm_floods, run_files

NOW = datetime(2026, 12, 28, 17, 0, tzinfo=timezone.utc)


def level(code, at, m):
    return {"station_code": code, "observed_at": at, "level_m": m}


def run_zip(folder, n, levels, stations=(), rain=()):
    run_files.write_run(folder / "work", levels, list(rain), list(stations))
    with zipfile.ZipFile(folder / f"{n}.zip", "w") as z:
        for f in (folder / "work").iterdir():
            z.write(f, f.name)


def merge(folder, root, msgs):
    readings, stations, _ = run_files.read_runs(folder, msgs.append)
    run_files.merge_readings(readings, root, msgs.append)
    run_files.merge_stations(stations, root)


def test_run_files_merge_without_duplicates_and_keep_the_saved_day(tmp_path):
    root, msgs = tmp_path / "training", []
    day = archive.archive_path(root, datetime(2026, 12, 28).date())
    archive.write_day(day, [level("'01", "2026-12-28T01:00:00Z", 1.0)], [])
    a, b = level("'01", "2026-12-28T02:00:00Z", 1.5), level("'01", "2026-12-28T17:00:00Z", 2.0)
    run_zip(tmp_path, 9, [a])
    run_zip(tmp_path, 10, [a, b])
    merge(tmp_path, root, msgs)
    assert archive.read_day(day)["level_m"].tolist() == [1.0, 1.5]
    assert archive.read_day(archive.archive_path(root, datetime(2026, 12, 29).date()))["level_m"].tolist() == [2.0]
    assert "1 new, 1 only in the saved day" in msgs[0]
    before = day.read_bytes()
    merge(tmp_path, root, msgs)
    assert day.read_bytes() == before


def test_damaged_files_and_wrong_values_are_skipped(tmp_path):
    root, msgs = tmp_path / "training", []
    (tmp_path / "1.zip").write_text("not a zip")
    run_zip(tmp_path, 2, [level("A", "2026-12-28T02:00:00Z", 1.5), level("B", "2026-12-28T02:00:00Z", 5000.0),
                          level("C", "bad time", 1.0)],
            rain=[{"station_code": "A", "observed_at": "2026-12-28T02:00:00Z", "hourly_mm": -3, "today_mm": 0}])
    merge(tmp_path, root, msgs)
    saved = archive.read_day(archive.archive_path(root, datetime(2026, 12, 28).date()))
    assert saved["station_code"].tolist() == ["A"]
    assert any("1.zip could not be read" in m for m in msgs) and any("3 wrong readings" in m for m in msgs)


def test_a_missing_position_never_erases_a_known_one(tmp_path):
    base = {"station_code": "A", "state": "Johor", "name": "Sg. A", "wl_danger": 4.0}
    run_zip(tmp_path, 1, [], [{**base, "lat": 1.5, "lon": 103.5}])
    run_zip(tmp_path, 2, [], [{**base, "lat": None, "lon": None, "wl_danger": 4.2}])
    merge(tmp_path, tmp_path / "training", [])
    s = json.loads((tmp_path / "training" / "stations.json").read_text(encoding="utf-8"))
    assert len(s) == 1 and (s[0]["lat"], s[0]["wl_danger"]) == (1.5, 4.2)


def test_the_switch_keeps_training_readings_out_of_supabase(tmp_path, monkeypatch):
    calls = []

    class Store:
        def insert(self, table, *a, **k):
            calls.append(table)

        def __getattr__(self, name):
            raise AssertionError(f"Supabase was used: {name}")
    monkeypatch.setattr(collect, "read_training", lambda *a: ([level("A", "2026-12-28T02:00:00Z", 1.5)], [], [], []))
    collect.log_training(None, Store(), NOW, lambda m: None, files=tmp_path / "f")
    assert calls == ["training_river_levels"]
    monkeypatch.setattr(archive, "TRAINING_IN_SUPABASE", False)
    collect.log_training(None, Store(), NOW, lambda m: None, files=tmp_path / "f")
    archive.run_training("archive", Store(), tmp_path, NOW.date())
    archive.run_training("cleanup", Store(), tmp_path, NOW.date())
    assert calls == ["training_river_levels"]
    assert len(pd.read_csv(tmp_path / "f" / "readings.csv")) == 1


def test_jkm_keeps_flood_centres_with_a_position_only(tmp_path):
    good = {"id": 84, "name": " SURAU  LAMA", "latti": 4.7, "longi": 103.1, "daerah": "Dungun", "mukim": "BESOL",
            "bencana": "Banjir", "mangsa": 12, "keluarga": 3}
    points = {11: [good, {**good, "id": 85, "bencana": "Kebakaran"}, {**good, "id": 86, "latti": 0}]}

    class R:
        def __init__(self, n):
            self.content = b"x" if n in points else b""
            self.n = n

        def raise_for_status(self):
            if self.n == 1:
                import requests
                raise requests.HTTPError("down")

        def json(self):
            return {"points": points[self.n]}
    rows, failed = jkm_floods.fetch(NOW, lambda url, params: R(params["a"]), lambda m: None)
    assert failed == ["Johor"]
    assert [(r["centre_id"], r["name"], r["district"], r["people"]) for r in rows] == [(84, "SURAU LAMA", "DUNGUN", 12)]

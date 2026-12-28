"""Exports readings as station_id,time,rainfall_mm,river_level_m for ml/. Archive first, Supabase only for newer days.

    python -m jps_logger.export --since 2026-11-17 [--stations ../ml/stations_klang.json] [--no-database] --out readings.csv
    python -m jps_logger.export --since 2026-12-26 --training --out readings_training.csv
"""
import argparse
import json
from datetime import date
from pathlib import Path

import pandas as pd

from .archive import (DATA_DIR, TABLES, TRAINING_DIR, TRAINING_IN_SUPABASE, TRAINING_TABLES, day_bounds,
                      read_archive)
from .rain import increments

COLUMNS = ["station_id", "time", "rainfall_mm", "river_level_m"]


def codes_from_stations_file(path):
    stations = json.loads(Path(path).read_text())
    codes = {s["id"] for s in stations}
    for s in stations:
        codes.update(s.get("upstream", []))
    return sorted(codes)


def database_since(since_ts, root):
    """Archive files hold Malaysian days, so the database takes over at Malaysian midnight."""
    days = [date.fromisoformat(p.name[:10]) for p in Path(root).glob("*/*/*.csv.gz")]
    return since_ts if not days else max(since_ts, pd.Timestamp(day_bounds(max(days))[1]))


def to_model_csv(levels, rain):
    """The same reading from archive and database is counted once."""
    lv = pd.DataFrame(levels, columns=["station_code", "observed_at", "level_m"])
    rn = pd.DataFrame(rain, columns=["station_code", "observed_at", "today_mm"])
    lv["observed_at"] = pd.to_datetime(lv["observed_at"], utc=True)
    rn["observed_at"] = pd.to_datetime(rn["observed_at"], utc=True)
    lv = lv.drop_duplicates(["station_code", "observed_at"], keep="last")
    rn = rn.drop_duplicates(["station_code", "observed_at"], keep="last")
    rn = increments(rn) if len(rn) else rn.assign(rainfall_mm=pd.Series(dtype=float))
    rn["observed_at"] = pd.to_datetime(rn["observed_at"], utc=True)
    both = pd.merge(lv, rn[["station_code", "observed_at", "rainfall_mm"]],
                    on=["station_code", "observed_at"], how="outer")
    both = both.sort_values(["station_code", "observed_at"])
    out = pd.DataFrame({
        "station_id": both["station_code"],
        "time": both["observed_at"].dt.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "rainfall_mm": both["rainfall_mm"],
        "river_level_m": both["level_m"],
    })
    return out[COLUMNS].reset_index(drop=True)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--since", required=True, help="first date or time to export (UTC), e.g. 2026-11-17")
    p.add_argument("--stations", help="only these stations (a stations JSON file) and their upstream stations")
    p.add_argument("--data", default=str(DATA_DIR), help="archive folder (default: data/ in the repository)")
    p.add_argument("--no-database", action="store_true", help="use the archive files only")
    p.add_argument("--training", action="store_true", help="export the training states instead")
    p.add_argument("--out", default="readings.csv")
    a = p.parse_args()
    since_ts = pd.Timestamp(a.since, tz="UTC")
    since = since_ts.strftime("%Y-%m-%dT%H:%M:%SZ")
    codes = codes_from_stations_file(a.stations) if a.stations else None
    root, tables = a.data, TABLES
    if a.training:
        root, tables = (TRAINING_DIR if a.data == str(DATA_DIR) else a.data), TRAINING_TABLES

    levels, rain = read_archive(root, (since_ts - pd.Timedelta(days=1)).date())
    keep = lambda r: (codes is None or r["station_code"] in codes) and pd.Timestamp(r["observed_at"]) >= since_ts
    levels, rain = [r for r in levels if keep(r)], [r for r in rain if keep(r)]
    if not a.no_database and (TRAINING_IN_SUPABASE or not a.training):
        from .store import Store
        store = Store()
        db_since = database_since(since_ts, root).strftime("%Y-%m-%dT%H:%M:%SZ")
        filters = [("observed_at", f"gte.{db_since}")]
        if codes:
            filters.append(("station_code", "in.(" + ",".join(codes) + ")"))
        levels += store.select_all(tables["level"][0], "station_code,observed_at,level_m", filters)
        rain += store.select_all(tables["rain"][0], "station_code,observed_at,today_mm", filters)
    df = to_model_csv(levels, rain)
    df.to_csv(a.out, index=False)
    print(f"Wrote {len(df)} rows for {df['station_id'].nunique()} stations to {a.out}")


if __name__ == "__main__":
    main()

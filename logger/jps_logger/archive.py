"""Daily archive to data/ so Supabase stays within the free plan. A day is deleted only after its file exists.

    python -m jps_logger.archive archive | cleanup | check-size
"""
import argparse
import gzip
import io
import json
import sys
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path

import pandas as pd

from .jps import MYT

DATA_DIR = Path(__file__).resolve().parents[2] / "data"
KEEP_DAYS = 14
# Set to False once the GitHub run files match the Supabase copy for two nights (run_files.py)
TRAINING_IN_SUPABASE = True
# The last OPEN_DAYS days are rewritten each run, because readings up to 24 h old can still arrive
ARCHIVE_FROM_DAYS_AGO = 1
OPEN_DAYS = 2
WARN_MB, FAIL_MB = 300.0, 400.0
COLUMNS = ["kind", "station_code", "observed_at", "level_m", "hourly_mm", "today_mm"]
TABLES = {"level": ("jps_river_levels", "station_code,observed_at,level_m"),
          "rain": ("jps_rainfall", "station_code,observed_at,hourly_mm,today_mm")}
TRAINING_DIR = DATA_DIR / "training"
TRAINING_TABLES = {"level": ("training_river_levels", "station_code,observed_at,level_m"),
                   "rain": ("training_rainfall", "station_code,observed_at,hourly_mm,today_mm")}
TRAINING_STATIONS = ("training_stations", "station_code,state,name,district,river_basin,lat,lon,has_river_level,has_rainfall,"
                     "wl_normal,wl_alert,wl_warning,wl_danger")


def today_myt(now=None):
    return (now or datetime.now(timezone.utc)).astimezone(MYT).date()


def day_bounds(d):
    start = datetime.combine(d, time(0), tzinfo=MYT).astimezone(timezone.utc)
    fmt = "%Y-%m-%dT%H:%M:%SZ"
    return start.strftime(fmt), (start + timedelta(days=1)).strftime(fmt)


def day_of(iso):
    return pd.Timestamp(iso).tz_convert("Asia/Kuala_Lumpur").date()


def archive_path(root, d):
    return Path(root) / f"{d:%Y}" / f"{d:%m}" / f"{d:%Y-%m-%d}.csv.gz"


def write_day(path, levels, rain):
    """Written the same way every time, so re-running never changes the file."""
    rows = [{"kind": "level", **r} for r in levels] + [{"kind": "rain", **r} for r in rain]
    df = pd.DataFrame(rows, columns=COLUMNS)
    if len(df):
        df["observed_at"] = pd.to_datetime(df["observed_at"], utc=True).dt.strftime("%Y-%m-%dT%H:%M:%SZ")
        df = df.sort_values(["kind", "station_code", "observed_at"])
    text = df.to_csv(index=False, lineterminator="\n")
    path.parent.mkdir(parents=True, exist_ok=True)
    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, mtime=0) as gz:
        gz.write(text.encode("utf-8"))
    path.write_bytes(buf.getvalue())
    return len(df)


def read_day(path):
    return pd.read_csv(path, compression="gzip", dtype={"station_code": str})


def read_archive(root, since_day):
    frames = [read_day(p) for p in sorted(Path(root).glob("*/*/*.csv.gz"))
              if date.fromisoformat(p.name[:10]) >= since_day]
    if not frames:
        return [], []
    df = pd.concat(frames, ignore_index=True)
    levels = df[df["kind"] == "level"][["station_code", "observed_at", "level_m"]]
    rain = df[df["kind"] == "rain"][["station_code", "observed_at", "hourly_mm", "today_mm"]]
    return levels.to_dict("records"), rain.to_dict("records")


def _first_day(store, tables=TABLES):
    times = [t for t in (store.first_time(t) for t, _ in tables.values()) if t]
    return min(day_of(t) for t in times) if times else None


def days_to_archive(first_day, today, root):
    if first_day is None:
        return []
    last = today - timedelta(days=ARCHIVE_FROM_DAYS_AGO)
    open_from = today - timedelta(days=OPEN_DAYS)
    days, d = [], first_day
    while d <= last:
        if d >= open_from or not archive_path(root, d).exists():
            days.append(d)
        d += timedelta(days=1)
    return days


def run_archive(store, root, today, out=print, tables=TABLES):
    written = 0
    for d in days_to_archive(_first_day(store, tables), today, root):
        start, end = day_bounds(d)
        span = [("observed_at", f"gte.{start}"), ("observed_at", f"lt.{end}")]
        levels = store.select_all(*tables["level"], span)
        rain = store.select_all(*tables["rain"], span)
        path = archive_path(root, d)
        before = path.read_bytes() if path.exists() else None
        n = write_day(path, levels, rain)
        if before is None:
            out(f"Archived {d}: {n} readings")
            written += 1
        elif path.read_bytes() != before:
            out(f"Updated {d} with late readings: {n} readings")
            written += 1
    out(f"{written} day(s) archived or updated")
    return 0


def run_cleanup(store, root, today, out=print, tables=TABLES):
    first = _first_day(store, tables)
    if first is None:
        out("Nothing stored yet")
        return 0
    keep_from = today - timedelta(days=KEEP_DAYS)
    deleted, d = 0, first
    while d < keep_from:
        if archive_path(root, d).exists():
            start, end = day_bounds(d)
            for table, _ in tables.values():
                store.delete_between(table, start, end)
            deleted += 1
        else:
            out(f"::warning::{d} is older than {KEEP_DAYS} days but has no archive file; kept in Supabase")
        d += timedelta(days=1)
    out(f"{deleted} archived day(s) removed from Supabase; keeping {keep_from} onwards")
    return 0


def write_training_stations(store, root):
    table, columns = TRAINING_STATIONS
    rows = sorted(store.select(table, [("select", columns)]), key=lambda r: r["station_code"])
    path = Path(root) / "stations.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(rows, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    return len(rows)


def run_training(step, store, root, today, out=print):
    if not TRAINING_IN_SUPABASE:
        return
    try:
        if step == "archive":
            run_archive(store, root, today, out, TRAINING_TABLES)
            out(f"{write_training_stations(store, root)} training stations saved")
        else:
            run_cleanup(store, root, today, out, TRAINING_TABLES)
    except RuntimeError as e:
        out(f"::warning::Training tables skipped: {e}")


def check_size(store, out=print):
    mb = store.storage_mb()
    if mb >= FAIL_MB:
        out(f"::error::Supabase database is {mb:.0f} MB (free limit 500 MB). Run Parts 1 and 2 of supabase/storage_check.sql.")
        return 1
    if mb >= WARN_MB:
        out(f"::warning::Supabase database is {mb:.0f} MB (free limit 500 MB)")
    else:
        out(f"Supabase database is {mb:.0f} MB (free limit 500 MB)")
    return 0


def main():
    p = argparse.ArgumentParser()
    p.add_argument("step", choices=["archive", "cleanup", "check-size"])
    p.add_argument("--data", default=str(DATA_DIR), help="archive folder (default: data/ in the repository)")
    p.add_argument("--training-data", default=str(TRAINING_DIR), help="training archive folder")
    a = p.parse_args()
    from .store import Store
    store = Store()
    if a.step == "archive":
        code = run_archive(store, a.data, today_myt())
        run_training("archive", store, a.training_data, today_myt())
    elif a.step == "cleanup":
        code = run_cleanup(store, a.data, today_myt())
        run_training("cleanup", store, a.training_data, today_myt())
    else:
        code = check_size(store)
    sys.exit(code)


if __name__ == "__main__":
    main()

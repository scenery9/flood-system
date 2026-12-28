"""Small files kept by each GitHub run and merged into data/ every night. This data does not need Supabase.

    python -m jps_logger.run_files FOLDER_OF_ZIPS [--data ../data]
"""
import argparse
import io
import json
import zipfile
from pathlib import Path

import pandas as pd

from .archive import COLUMNS, DATA_DIR, TRAINING_STATIONS, archive_path, day_of, read_day
from .jkm_floods import COLUMNS as JKM_COLUMNS, KEY as JKM_KEY
from .weather import write_table

READINGS, STATIONS, JKM = "readings.csv", "stations.json", "jkm.csv"
KEY = ["kind", "station_code", "observed_at"]
STATION_COLUMNS = TRAINING_STATIONS[1].split(",")
LIMITS = {"level_m": (-100, 1000), "hourly_mm": (0, 1000), "today_mm": (0, 2000)}


def write_run(folder, levels, rain, stations):
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    rows = [{"kind": "level", **r} for r in levels] + [{"kind": "rain", **r} for r in rain]
    pd.DataFrame(rows, columns=COLUMNS).to_csv(folder / READINGS, index=False)
    (folder / STATIONS).write_text(json.dumps([{c: s.get(c) for c in STATION_COLUMNS} for s in stations],
                                              ensure_ascii=False), encoding="utf-8")


def read_runs(folder, out=print):
    """Readings, stations and JKM rows from every run file. A damaged file is skipped, not guessed."""
    readings, jkm, stations = [], [], {}
    for path in sorted(Path(folder).glob("*.zip"), key=lambda p: (len(p.stem), p.stem)):  # run order, newest last
        try:
            with zipfile.ZipFile(path) as z:
                names = set(z.namelist())
                if READINGS in names:
                    readings.append(pd.read_csv(io.BytesIO(z.read(READINGS)), dtype={"station_code": str})[COLUMNS])
                if JKM in names:
                    jkm.append(pd.read_csv(io.BytesIO(z.read(JKM)))[JKM_COLUMNS])
                if STATIONS in names:
                    for s in json.loads(z.read(STATIONS)):
                        old = stations.setdefault(s["station_code"], {})
                        old.update({c: s[c] for c in STATION_COLUMNS if s.get(c) is not None})
        except (zipfile.BadZipFile, OSError, ValueError, KeyError, TypeError) as e:
            out(f"::warning::{path.name} could not be read: {type(e).__name__}")
    return (pd.concat(readings, ignore_index=True) if readings else pd.DataFrame(columns=COLUMNS), stations,
            pd.concat(jkm, ignore_index=True) if jkm else pd.DataFrame(columns=JKM_COLUMNS))


def good_readings(df):
    at = pd.to_datetime(df["observed_at"], utc=True, errors="coerce", format="ISO8601")
    ok = df["kind"].isin(["level", "rain"]) & df["station_code"].notna() & at.notna()
    for col, (low, high) in LIMITS.items():
        v = pd.to_numeric(df[col], errors="coerce")
        ok &= df[col].isna() | v.between(low, high)
    ok &= (df["kind"] != "level") | df["level_m"].notna()
    df = df[ok].assign(observed_at=at[ok].dt.strftime("%Y-%m-%dT%H:%M:%SZ"))
    return df.drop_duplicates(KEY, keep="last")


def merge_readings(df, root, out=print):
    good = good_readings(df)
    if len(good) < len(df.drop_duplicates(KEY)):
        out(f"::warning::{len(df.drop_duplicates(KEY)) - len(good)} wrong readings dropped")
    for d, part in good.groupby(good["observed_at"].map(day_of)):
        path = archive_path(root, d)
        new, old = set(map(tuple, part[KEY].values)), set()
        if path.exists():
            old = set(map(tuple, read_day(path)[KEY].values))
        out(f"{d}: {len(new)} readings in the run files, {len(new - old)} new, {len(old - new)} only in the saved day")
    return write_table(root, good.to_dict("records"), COLUMNS, "observed_at", KEY)


def merge_stations(stations, root):
    path = Path(root) / "stations.json"
    rows = {s["station_code"]: s for s in json.loads(path.read_text(encoding="utf-8"))} if path.exists() else {}
    for code, s in stations.items():
        rows[code] = {**dict.fromkeys(STATION_COLUMNS), **rows.get(code, {}), **s}
    if stations:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps([rows[k] for k in sorted(rows)], indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    return len(rows)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("folder")
    p.add_argument("--data", default=str(DATA_DIR))
    a = p.parse_args()
    readings, stations, jkm = read_runs(a.folder)
    root = Path(a.data)
    merge_readings(readings, root / "training")
    print(f"{merge_stations(stations, root / 'training')} training stations")
    print(f"{len(jkm)} JKM centre rows, "
          f"{write_table(root / 'incidents' / 'jkm', jkm.to_dict('records'), JKM_COLUMNS, 'seen_at', JKM_KEY)} day file(s) changed")


if __name__ == "__main__":
    main()

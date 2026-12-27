"""Daily update of the AI's station list, from the archive's last 14 days. Run after the archive step.

    python -m jps_logger.station_list --message ../list_message.txt
"""
import argparse
import json
import re
from datetime import timedelta
from pathlib import Path

import pandas as pd

from .archive import DATA_DIR, day_bounds, read_archive, today_myt
from .stations_file import MIN_RANGE_M, thresholds_ok, to_entry, write_stations

ML_DIR = Path(__file__).resolve().parents[2] / "ml"
WINDOW_DAYS = 14
ADD_READINGS = 300
KEEP_READINGS = 100  # lower than ADD_READINGS, so a station with gaps does not go on and off the list
MAX_REMOVED = 10
SAFE_ID = re.compile(r"[A-Za-z0-9_-]{3,30}")


def window_stats(levels, today):
    """Count, usual range (5th to 95th percentile) and median per station, over the finished days."""
    df = pd.DataFrame(levels, columns=["station_code", "observed_at", "level_m"]).dropna(subset=["level_m"])
    df["level_m"] = df["level_m"].astype(float)
    df["observed_at"] = pd.to_datetime(df["observed_at"], utc=True)
    start, end = (pd.Timestamp(day_bounds(d)[0]) for d in (today - timedelta(days=WINDOW_DAYS), today))
    df = df[(df["observed_at"] >= start) & (df["observed_at"] < end)].drop_duplicates(["station_code", "observed_at"])
    g = df.groupby("station_code")["level_m"]
    out = pd.DataFrame({"n": g.size(), "range": g.quantile(0.95) - g.quantile(0.05), "median": g.median()})
    return out.to_dict("index")


def why_not_added(row, s):
    if not thresholds_ok(row):
        return "wrong_flood_levels"
    if s["n"] < ADD_READINGS:
        return "few_readings"
    if s["range"] < MIN_RANGE_M:
        return "stuck_sensor"
    return "wrong_flood_levels" if s["median"] >= row["wl_alert"] else None


def why_removed(s):
    """High water is never a reason, because a long flood would then switch the forecast off."""
    if s is None or s["n"] < KEEP_READINGS:
        return "few_readings"
    return "stuck_sensor" if s["n"] >= ADD_READINGS and s["range"] < MIN_RANGE_M else None


def update(stations, rows, stats, protected=()):
    """New list, reasons for left-out stations that send readings, added entries and removed (entry, reason)."""
    removed = [(s, r) for s in stations if s["id"] not in protected and not s.get("upstream")
               for r in [why_removed(stats.get(s["id"]))] if r]
    if len(removed) > MAX_REMOVED:
        raise ValueError(f"{len(removed)} stations would be removed (limit {MAX_REMOVED}), so nothing was changed")
    gone = {s["id"] for s, _ in removed}
    kept = [s for s in stations if s["id"] not in gone]
    reasons = {s["id"]: r for s, r in removed if s["id"] in stats}
    listed, added = {s["id"] for s in stations}, []
    for row in sorted(rows, key=lambda r: r["station_code"]):
        code = row["station_code"]
        if code in listed or code not in stats or row.get("wl_danger") is None or not SAFE_ID.fullmatch(code):
            continue
        reason = why_not_added(row, stats[code])
        if reason:
            reasons[code] = reason
        elif row.get("lat") is not None and row.get("lon") is not None:
            added.append(to_entry(row))
    return kept + added, dict(sorted(reasons.items())), added, removed


def message(added, removed):
    # Names come from JPS, so @ and # are dropped to stop GitHub linking them
    name = lambda s: re.sub(r"[@#\s]+", " ", s["name"]).strip()
    lines = [f"Update AI station list ({len(added)} added, {len(removed)} removed)", ""]
    lines += [f"Added {s['id']} {name(s)}" for s in added]
    lines += [f"Removed {s['id']} {name(s)}, {r.replace('_', ' ')}" for s, r in removed]
    return "\n".join(lines) + "\n"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--data", default=str(DATA_DIR))
    p.add_argument("--ml", default=str(ML_DIR))
    p.add_argument("--message", required=True, help="file for the commit message")
    a = p.parse_args()
    from .store import Store
    ml, today = Path(a.ml), today_myt()
    read = lambda name: json.loads((ml / name).read_text(encoding="utf-8"))
    rows = Store().select("jps_stations", [("select", "*")])
    stats = window_stats(read_archive(a.data, today - timedelta(days=WINDOW_DAYS))[0], today)
    try:
        stations, reasons, added, removed = update(read("stations_training.json"), rows, stats,
                                                   {s["id"] for s in read("stations_klang.json")})
    except ValueError as e:
        print(f"::warning::AI station list: {e}")
        return
    write_stations(ml / "stations_training.json", stations)
    (ml / "stations_not_covered.json").write_text(json.dumps(reasons, indent=2) + "\n", encoding="utf-8")
    text = message(added, removed)
    Path(a.message).write_text(text, encoding="utf-8")
    print(text + f"{len(stations)} stations on the list, {len(reasons)} left out that send readings")


if __name__ == "__main__":
    main()

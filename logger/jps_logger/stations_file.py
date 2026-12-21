"""Stations file for ml/ with JPS thresholds. --data also drops stuck, mostly offline or badly-set stations.

    python -m jps_logger.stations_file --base ../ml/stations_klang.json [--data ../data] --out ../ml/stations_training.json
    python -m jps_logger.stations_file --add-positions ../ml/stations_training.json
"""
import argparse
import json
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd

from . import jps
from .archive import read_archive

THRESHOLDS = (("normal", "wl_normal"), ("alert", "wl_alert"), ("warning", "wl_warning"), ("danger", "wl_danger"))
MIN_RANGE_M = 0.05


def thresholds_ok(row):
    """JPS gives 0 for a level it has not set, so 0 is rejected."""
    normal, alert, warning, danger = (row.get(src) for _, src in THRESHOLDS)
    if None in (normal, alert, warning, danger) or 0 in (alert, warning, danger):
        return False
    return normal < alert <= warning <= danger


def readings_ok(stats, alert, min_readings):
    if stats is None or stats["n"] < min_readings:
        return False
    return stats["max"] - stats["min"] >= MIN_RANGE_M and stats["median"] < alert


def to_entry(row):
    entry = {"id": row["station_code"], "name": row["name"], "state": row.get("state") or "Selangor"}
    if row.get("river_basin"):
        entry["river"] = row["river_basin"]
    if row.get("district"):
        entry["district"] = row["district"]
    for dst, src in THRESHOLDS:
        entry[dst] = row[src]
    if row.get("lat") is not None and row.get("lon") is not None:
        entry["lat"], entry["lon"] = round(row["lat"], 5), round(row["lon"], 5)
    return entry


def _mean_position(points):
    return (round(sum(p[0] for p in points) / len(points), 5),
            round(sum(p[1] for p in points) / len(points), 5)) if points else None


def add_positions(stations, station_rows):
    """Stations without a position get their district (else state) average, marked in "position"."""
    pos = {r["station_code"]: (r["lat"], r["lon"]) for r in station_rows
           if r.get("lat") is not None and r.get("lon") is not None}
    out, by_district, by_state = [], {}, {}
    for s in stations:
        s = {k: v for k, v in s.items() if k not in ("lat", "lon", "position")}
        if s["id"] in pos:
            s["lat"], s["lon"] = round(pos[s["id"]][0], 5), round(pos[s["id"]][1], 5)
            key = (s.get("state"), (s.get("district") or "").upper())
            by_district.setdefault(key, []).append(pos[s["id"]])
            by_state.setdefault(s.get("state"), []).append(pos[s["id"]])
        out.append(s)
    missing = []
    for s in out:
        if "lat" in s:
            continue
        d = _mean_position(by_district.get((s.get("state"), (s.get("district") or "").upper()), []))
        st = _mean_position(by_state.get(s.get("state"), []))
        if d:
            s["lat"], s["lon"], s["position"] = d[0], d[1], "district"
        elif st:
            s["lat"], s["lon"], s["position"] = st[0], st[1], "state"
        else:
            missing.append(s["id"])
    return out, missing


def write_stations(path, stations):
    text = "[\n" + ",\n".join("  " + json.dumps(s, ensure_ascii=False) for s in stations) + "\n]\n"
    Path(path).write_text(text, encoding="utf-8")


def build(station_rows, base=(), reading_stats=None, min_readings=0):
    base = list(base)
    taken = {s["id"] for s in base}
    out = []
    for row in sorted(station_rows, key=lambda r: r["station_code"]):
        code = row["station_code"]
        if code in taken or not row.get("has_river_level") or not thresholds_ok(row):
            continue
        if reading_stats is not None and not readings_ok(reading_stats.get(code), row["wl_alert"], min_readings):
            continue
        taken.add(code)
        out.append(to_entry(row))
    return base + out


def fetch_station_rows(fetch, now):
    payloads = [fetch(f"StationRiverLevels/GetWLAllStationData/{d}") for d in jps.DISTRICT_IDS]
    return jps.station_rows(payloads, [], fetch("StationRiverLevels"), [], now)


def fetch_melaka_rows(fetch_page, now, problems=None):
    from .collect import _Run  # same readers as the logger, so codes match
    problems = [] if problems is None else problems
    run = _Run(None, fetch_page, None, now, problems)
    site = run.read("Melaka", "river", "melaka-site")
    pib = run.read("Melaka", "river", "publicinfobanjir")
    rows = {r["station_code"]: r for r in site.stations}
    for r in pib.plain:
        rows.setdefault(r["station_code"], r)
    return list(rows.values())


def level_stats(levels):
    if not levels:
        return {}
    df = pd.DataFrame(levels).drop_duplicates(["station_code", "observed_at"])
    g = df.groupby("station_code")["level_m"].agg(["size", "min", "max", "median"])
    return {code: {"n": int(r["size"]), "min": float(r["min"]), "max": float(r["max"]),
                   "median": float(r["median"])} for code, r in g.iterrows()}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--out", help="stations file to write (not needed with --add-positions)")
    p.add_argument("--add-positions", metavar="FILE", help="only add lat/lon to this existing stations file")
    p.add_argument("--base", help="stations file whose entries are kept as they are (e.g. stations_klang.json)")
    p.add_argument("--data", help="archive folder; also checks each station's logged readings")
    p.add_argument("--since", default="2026-11-20", help="first archive day checked (default 2026-11-20)")
    p.add_argument("--min-readings", type=int, default=300)
    p.add_argument("--selangor-only", action="store_true", help="leave out the Melaka stations")
    a = p.parse_args()
    if a.add_positions:
        return _add_positions_main(a)
    if not a.out:
        p.error("--out is required")
    base = json.loads(Path(a.base).read_text()) if a.base else []
    now = datetime.now(timezone.utc)
    rows = fetch_station_rows(jps.get_json, now)
    if not a.selangor_only:
        from .collect import get_page
        problems = []
        rows += fetch_melaka_rows(get_page, now, problems)
        for p in problems:
            print(f"::warning::Could not read {p}")
    stats = level_stats(read_archive(a.data, pd.Timestamp(a.since).date())[0]) if a.data else None
    stations = build(rows, base, stats, a.min_readings)
    write_stations(a.out, stations)
    kept = {s["id"] for s in stations}
    left_out = sum(1 for r in rows if r.get("has_river_level") and r["station_code"] not in kept)
    print(f"Wrote {len(stations)} stations to {a.out} ({len(base)} from --base); {left_out} river "
          f"stations left out ({'thresholds or readings' if stats is not None else 'thresholds'} not usable)")


def _add_positions_main(a):
    stations = json.loads(Path(a.add_positions).read_text(encoding="utf-8"))
    now = datetime.now(timezone.utc)
    rows = fetch_station_rows(jps.get_json, now)
    if not a.selangor_only:
        from .collect import get_page
        problems = []
        rows += fetch_melaka_rows(get_page, now, problems)
        for p in problems:
            print(f"::warning::Could not read {p}")
    out, missing = add_positions(stations, rows)
    write_stations(a.add_positions, out)
    exact = sum(1 for s in out if "lat" in s and "position" not in s)
    area = sum(1 for s in out if "position" in s)
    print(f"Positions: {exact} exact, {area} district/state average, {len(missing)} none {missing}")


if __name__ == "__main__":
    main()

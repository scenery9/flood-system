"""One logging run for Selangor and Melaka, plus the training states. Each state falls back to its second source
when the first fails.

    python -m jps_logger.collect [--dry-run] [--training-files FOLDER]
"""
import argparse
import functools
import sys
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone

import requests

from . import jps, melaka, publicinfobanjir as pib

SOURCES = {
    "Selangor": ("selangor-api", "publicinfobanjir"),
    # The Melaka site has positions, and publicinfobanjir adds stations it does not list
    "Melaka": ("melaka-site", "publicinfobanjir"),
}
ALWAYS_BOTH = {"Melaka"}

# Same Melaka station under a different code on publicinfobanjir, stored under the site's code
MELAKA_CODES = {
    "0270231WL": "0270231",   # Sg. Siput di Jamb. Sg. Simpang Ampat
    "0290161WL": "2322415",   # Sg. Durian Tunggal di Bt. 11 Air Resam
    "0290221WL": "029022WL",  # Pintu Air Durian Tunggal D/S
    "0290301RF": "2421004",   # Kg. Sg. Siput (rain)
}
KINDS = {"river": "river level", "rain": "rainfall"}
TRAINING_STATES = ("Kelantan", "Terengganu", "Pahang", "Johor")
TRAINING_TABLES = {"stations": "training_stations", "river": "training_river_levels", "rain": "training_rainfall"}
ID_COLUMNS = {"river": "jps_wl_id", "rain": "jps_rf_id"}
_NO_POSITION = ("lat", "lon", "jps_wl_id", "jps_rf_id")


@dataclass
class Part:
    readings: list = field(default_factory=list)
    stations: list = field(default_factory=list)
    plain: list = field(default_factory=list)     # station rows without position columns
    read: bool = False
    complete: bool = False
    note: str = ""
    problems: dict = field(default_factory=dict)  # code -> why the reading was skipped


class _Run:
    def __init__(self, fetch, fetch_page, store, now, problems):
        self.fetch, self.fetch_page, self.store, self.now, self.problems = fetch, fetch_page, store, now, problems
        self._lists = None
        self._ids = {"river": {}, "rain": {}}  # national id -> Selangor code
        self._stored_ids = None
        self._api_down = False

    def _station_lists(self):
        if self._api_down:
            return {"wl": [], "rf": []}
        if self._lists is None:
            self._lists = {}
            for name, path in (("wl", "StationRiverLevels"), ("rf", "StationRainfalls")):
                try:
                    self._lists[name] = self.fetch(path)
                except Exception as e:  # noqa: BLE001
                    self._lists[name] = []
                    self.problems.append(f"station positions ({name}): {type(e).__name__}")
        return self._lists

    def selangor_api(self, state, kind):
        prefix = ("StationRiverLevels/GetWLAllStationData" if kind == "river"
                  else "StationRainfalls/GetRFAllStationData")
        payloads, failed = [], 0
        for d in jps.DISTRICT_IDS:
            if self._api_down:
                break
            try:
                payloads.append(self.fetch(f"{prefix}/{d}"))
            except requests.ConnectionError as e:
                self._api_down = True
                self.problems.append(f"Selangor API unreachable ({type(e).__name__}), using the second source")
            except Exception as e:  # noqa: BLE001 - report and carry on with other districts
                failed += 1
                self.problems.append(f"district {d} {KINDS[kind]}: {type(e).__name__}")
        if not payloads:
            return Part()
        to_rows = jps.river_level_rows if kind == "river" else jps.rainfall_rows
        readings = [r for p in payloads for r in to_rows(p, self.now)]
        lists = self._station_lists()
        wl, rf = (payloads, []) if kind == "river" else ([], payloads)
        self._ids[kind].update(jps.id_map(payloads))
        problems = {}
        if kind == "river":
            for p in payloads:
                problems.update(jps.river_level_problems(p, self.now))
        return Part(readings=readings, stations=jps.station_rows(wl, rf, lists["wl"], lists["rf"], self.now),
                    read=True, complete=failed == 0 and bool(readings), problems=problems)

    def _page(self, state, kind, source, url, parse):
        if self.fetch_page is None:
            return None
        try:
            found = parse(self.fetch_page(url))
        except Exception as e:  # noqa: BLE001 - report and carry on
            self.problems.append(f"{state} {KINDS[kind]} page ({source}): {type(e).__name__}")
            return None
        if not found:
            self.problems.append(f"{state} {KINDS[kind]} page ({source}): no stations found "
                                 f"(page layout may have changed)")
        return found

    @staticmethod
    def _readings(kind, rows, now):
        return (melaka.river_level_rows if kind == "river" else melaka.rainfall_rows)(rows, now)

    def melaka_site(self, state, kind):
        url, parse = ((melaka.RIVER_URL, melaka.river_stations) if kind == "river"
                      else (melaka.RAIN_URL, melaka.rain_stations))
        found = self._page(state, kind, "melaka-site", url, parse)
        if found is None:
            return Part()
        river, rain = (found, []) if kind == "river" else ([], found)
        readings = self._readings(kind, found, self.now)
        return Part(readings=readings, stations=melaka.station_rows(river, rain, self.now),
                    read=bool(found), complete=bool(readings), problems=self._problems(kind, found))

    def _problems(self, kind, rows):
        return melaka.river_level_problems(rows, self.now) if kind == "river" else {}

    def publicinfobanjir(self, state, kind):
        url, parse = ((pib.river_url(state), pib.river_stations) if kind == "river"
                      else (pib.rain_url(state), pib.rain_stations))
        found = self._page(state, kind, "publicinfobanjir", url, parse)
        if found is None:
            return Part()
        note = ""
        if state == "Selangor":
            # Station details are not written, so the Selangor feed's names and positions stay
            ids = self._selangor_ids(kind)
            mapped = [dict(s, code=ids[s["code"]]) for s in found if s["code"] in ids]
            if len(mapped) < len(found):
                note = f"{len(found) - len(mapped)} unmatched stations skipped"
            readings = self._readings(kind, mapped, self.now)
            return Part(readings=readings, read=bool(found), complete=bool(readings), note=note,
                        problems=self._problems(kind, mapped))
        renamed = [dict(s, code=MELAKA_CODES[s["code"]]) for s in found if s["code"] in MELAKA_CODES]
        same = [s for s in found if s["code"] not in MELAKA_CODES]
        river, rain = (same, []) if kind == "river" else ([], same)
        plain = [{k: v for k, v in r.items() if k not in _NO_POSITION}
                 for r in melaka.station_rows(river, rain, self.now, state=state)]
        readings = self._readings(kind, same + renamed, self.now)
        return Part(readings=readings, plain=plain, read=bool(found), complete=bool(readings),
                    problems=self._problems(kind, same + renamed))

    def _selangor_ids(self, kind):
        if self._stored_ids is None:
            self._stored_ids = {"river": {}, "rain": {}}
            select = getattr(self.store, "select", None)
            if select is not None:
                try:
                    rows = select("jps_stations", [("select", "station_code,jps_wl_id,jps_rf_id"),
                                                   ("state", "eq.Selangor")])
                    for r in rows:
                        for k, col in ID_COLUMNS.items():
                            if r.get(col):
                                self._stored_ids[k][str(r[col]).strip()] = r["station_code"]
                except Exception as e:  # noqa: BLE001
                    self.problems.append(f"stored Selangor station ids: {type(e).__name__}")
        return {**self._stored_ids[kind], **self._ids[kind]}

    def read(self, state, kind, source):
        return getattr(self, source.replace("-", "_"))(state, kind)


def _unique_readings(rows):
    """One row per station and time. The first source wins."""
    out = {}
    for r in rows:
        out.setdefault((r["station_code"], r["observed_at"]), r)
    return list(out.values())


# A 0.00 that jumps more than ZERO_JUMP_M from the previous reading is a feed glitch. Same rule as ml features.py.
ZERO_JUMP_M = 0.3
ZERO_PREVIOUS_MAX = timedelta(hours=2)


def _ts(iso):
    t = datetime.fromisoformat(iso.replace("Z", "+00:00"))
    return (t if t.tzinfo else t.replace(tzinfo=timezone.utc)).astimezone(timezone.utc)


def drop_zero_glitches(levels, previous):
    """(kept rows, dropped rows), checked against the latest stored reading and each other."""
    last = dict(previous)
    kept, dropped = [], []
    for r in sorted(levels, key=lambda x: (x["station_code"], x["observed_at"])):
        prev = last.get(r["station_code"])
        glitch = False
        if r["level_m"] == 0 and prev is not None and prev[0] is not None:
            gap = _ts(r["observed_at"]) - _ts(prev[1])
            glitch = timedelta(0) < gap <= ZERO_PREVIOUS_MAX and abs(prev[0]) > ZERO_JUMP_M
        (dropped if glitch else kept).append(r)
        if not glitch:
            last[r["station_code"]] = (r["level_m"], r["observed_at"])
    return kept, dropped


def _previous_levels(store, codes):
    if not codes:
        return {}
    rows = store.select("jps_latest", [("select", "station_code,level_m,level_at"),
                                       ("station_code", "in.(" + ",".join(sorted(codes)) + ")")])
    out = {}
    for row in rows:
        if row.get("level_m") is not None and row.get("level_at"):
            out[row["station_code"]] = (float(row["level_m"]), row["level_at"])
    return out


def _merge_stations(rows):
    """One row per station, so rain and river rows do not undo each other."""
    out = {}
    for r in rows:
        old = out.get(r["station_code"])
        if old is None:
            out[r["station_code"]] = dict(r)
            continue
        for k, v in r.items():
            if k.startswith("has_"):
                old[k] = bool(old.get(k)) or bool(v)
            elif old.get(k) is None and v is not None:
                old[k] = v
    return list(out.values())


PROBLEM_COLUMNS = ("wl_problem", "wl_problem_at")
# Columns from later SQL files. Rows are sent without them until that file is run.
OPTIONAL_COLUMNS = ((tuple(ID_COLUMNS.values()), "supabase/sources.sql"),
                    (PROBLEM_COLUMNS, "supabase/reading_problems.sql"))


def _insert_stations(store, rows, out):
    if not rows:
        return
    rows = [dict(r) for r in rows]
    for _ in OPTIONAL_COLUMNS:
        try:
            store.insert("jps_stations", rows, ["station_code"], update_existing=True)
            return
        except RuntimeError as e:
            missing = [(cols, f) for cols, f in OPTIONAL_COLUMNS
                       if any(c in str(e) for c in cols) and any(c in r for r in rows for c in cols)]
            if not missing:
                raise
            cols, sql_file = missing[0]
            out(f"::warning::jps_stations has no {', '.join(cols)} columns yet; run {sql_file}")
            rows = [{k: v for k, v in r.items() if k not in cols} for r in rows]
    store.insert("jps_stations", rows, ["station_code"], update_existing=True)


def run(fetch, store, now, out=print, fetch_page=None, sources=None):
    sources = sources or SOURCES
    problems, used = [], []
    r = _Run(fetch, fetch_page, store, now, problems)
    levels, rain, stations, plain, anything = [], [], [], [], False
    river_problems = {}
    for state, order in sources.items():
        for kind in KINDS:
            parts = []
            for source in order:
                part = r.read(state, kind, source)
                parts.append((source, part))
                if part.complete and state not in ALWAYS_BOTH:
                    break
            anything = anything or any(p.read for _, p in parts)
            rows = _unique_readings([row for _, p in parts for row in p.readings])
            (levels if kind == "river" else rain).extend(rows)
            if kind == "river":  # a good reading from any source clears the problem
                good = {row["station_code"] for row in rows}
                for _, p in parts:
                    for code, why in p.problems.items():
                        if code not in good:
                            river_problems.setdefault(code, why)
            for _, p in parts:
                stations += p.stations
                plain += p.plain
            used.append(f"{state} {KINDS[kind]}: " + " + ".join(
                f"{s} ({len(p.readings)}{', ' + p.note if p.note else ''})" for s, p in parts if p.read or p.readings)
                        if any(p.read for _, p in parts) else f"{state} {KINDS[kind]}: nothing read")

    stations = _merge_stations(stations)
    have = {s["station_code"] for s in stations}
    plain = [s for s in _merge_stations(plain) if s["station_code"] not in have]
    levels, rain = _unique_readings(levels), _unique_readings(rain)

    for p in problems:
        out(f"::warning::Could not read {p}")
    for u in used:
        out(u)
    if not anything:
        out("::error::No JPS data could be read in this run")
        return 1
    zero_codes = {r["station_code"] for r in levels if r["level_m"] == 0}
    if zero_codes:
        try:
            previous = _previous_levels(store, zero_codes) if store is not None else {}
        except RuntimeError as e:  # cannot check, so keep the readings
            out(f"::warning::Could not check 0.00 m readings against earlier ones: {e}")
            previous = {}
        levels, dropped = drop_zero_glitches(levels, previous)
        kept = {r["station_code"] for r in levels}
        for r in dropped:
            out(f"Skipped a 0.00 m glitch at {r['station_code']} ({r['observed_at']})")
            if r["station_code"] not in kept:
                river_problems[r["station_code"]] = "glitch"
    stamp = now.strftime("%Y-%m-%dT%H:%M:%SZ")
    for row in stations + plain:  # one Supabase request needs the same keys on every row
        why = river_problems.get(row["station_code"]) if row.get("has_river_level") else None
        row["wl_problem"], row["wl_problem_at"] = why, (stamp if why else None)
    if river_problems:
        counts = {}
        for why in river_problems.values():
            counts[why] = counts.get(why, 0) + 1
        out("River stations without a usable reading: " + ", ".join(f"{k} {v}" for k, v in sorted(counts.items())))
    if store is not None:
        _insert_stations(store, stations, out)
        if plain:
            _insert_stations(store, plain, out)
        store.insert("jps_river_levels", levels, ["station_code", "observed_at"])
        store.insert("jps_rainfall", rain, ["station_code", "observed_at"])
    n_melaka = sum(1 for s in stations + plain if s.get("state") == "Melaka")
    out(f"Read {len(stations) + len(plain)} stations ({n_melaka} in Melaka): {len(levels)} river levels, "
        f"{len(rain)} rainfall readings ({len(problems)} problems)"
        f"{' - dry run, nothing stored' if store is None else ''}")
    return 0


def _map_positions(fetch_page, problems):
    try:
        return pib.map_positions(fetch_page(pib.MAP_FEED_URL))
    except Exception as e:  # noqa: BLE001 - readings are still worth storing without positions
        problems.append(f"JPS map feed (station positions): {type(e).__name__}")
        return {}


def read_training(fetch_page, now, problems, states=TRAINING_STATES):
    """Training-state stations with positions, and their river and rain readings."""
    r = _Run(None, fetch_page, None, now, problems)
    positions = _map_positions(fetch_page, problems)
    levels, rain, stations, counts = [], [], [], []
    for state in states:
        found = {}
        for kind in KINDS:
            url, parse = ((pib.river_url(state), pib.river_stations) if kind == "river"
                          else (pib.rain_url(state), pib.rain_stations))
            found[kind] = pib.add_positions(r._page(state, kind, "publicinfobanjir", url, parse) or [], positions)
        levels += r._readings("river", found["river"], now)
        rain += r._readings("rain", found["rain"], now)
        stations += [{k: v for k, v in s.items() if k not in ID_COLUMNS.values()}
                     for s in melaka.station_rows(found["river"], found["rain"], now, state=state)]
        counts.append(f"{state} {len(found['river'])} river, {len(found['rain'])} rain")
    return levels, rain, stations, counts


def log_training(fetch_page, store, now, out=print, states=TRAINING_STATES, files=None):
    problems = []
    levels, rain, stations, counts = read_training(fetch_page, now, problems, states)
    placed = sum(s["lat"] is not None for s in stations)
    levels, _ = drop_zero_glitches(_unique_readings(levels), {})
    rain = _unique_readings(rain)
    total = len(levels) + len(rain)
    levels = [r for r in levels if -100 < r["level_m"] < 1000]
    rain = [r for r in rain if all(r.get(k) is None or 0 <= r[k] < cap
                                   for k, cap in (("hourly_mm", 1000), ("today_mm", 2000)))]
    for p in problems:
        out(f"::warning::Training states: could not read {p}")
    out("Training states: " + "; ".join(counts) + f"; {placed}/{len(stations)} stations placed on the map")
    if len(levels) + len(rain) < total:
        out(f"Training states: {total - len(levels) - len(rain)} out-of-range readings dropped")
    if files is not None:
        from .run_files import write_run
        write_run(files, levels, rain, _merge_stations(stations))
    from .archive import TRAINING_IN_SUPABASE
    if store is None or not TRAINING_IN_SUPABASE:
        return
    try:
        for table, rows, update in ((TRAINING_TABLES["stations"], _merge_stations(stations), True),
                                    (TRAINING_TABLES["river"], levels, False),
                                    (TRAINING_TABLES["rain"], rain, False)):
            if rows:
                store.insert(table, rows, ["station_code"] if update else ["station_code", "observed_at"],
                             update_existing=update)
    except RuntimeError as e:
        out(f"::warning::Training states not stored: {e}")


def get_page(url, session=None):
    s = session or requests
    r = s.get(url, headers=jps.HEADERS, timeout=jps.TIMEOUT_S)
    r.raise_for_status()
    return r.text


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--training-files", help="also save the training states' readings in this folder")
    a = p.parse_args()
    session = requests.Session()
    store = None
    if not a.dry_run:
        from .store import Store
        store = Store()
    now = datetime.now(timezone.utc)
    page = functools.partial(get_page, session=session)
    code = run(lambda path: jps.get_json(path, session), store, now, fetch_page=page)
    log_training(page, store, now, files=a.training_files)
    sys.exit(code)


if __name__ == "__main__":
    main()

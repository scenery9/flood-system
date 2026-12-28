"""Saves the flood relief centres that JKM has open now, for model training. JKM shows no past list.

    python -m jps_logger.jkm_floods [--out ../data/incidents/jkm | --csv jkm.csv]
"""
import argparse
import sys
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
import requests

from .archive import DATA_DIR
from .jkm_pps import URL
from .jps import HEADERS, TIMEOUT_S
from .publicinfobanjir import _coord
from .weather import write_table

STATE_IDS = {"Johor": 1, "Kelantan": 3, "Melaka": 4, "Pahang": 6, "Selangor": 10, "Terengganu": 11}
JKM_DIR = DATA_DIR / "incidents" / "jkm"
COLUMNS = ["seen_at", "centre_id", "name", "state", "district", "mukim", "lat", "lon", "people", "families"]
KEY = ["seen_at", "centre_id"]


def _count(v):
    try:
        return max(int(v), 0)
    except (TypeError, ValueError):
        return None


def clean(point, state, seen_at):
    """One open flood centre, or None for other disasters and rows without an ID or a position."""
    lat, lon = _coord(point.get("latti"), 0.5, 7.5), _coord(point.get("longi"), 99.0, 120.0)
    if str(point.get("bencana") or "").strip().lower() != "banjir" or not point.get("id") or None in (lat, lon):
        return None
    text = {k: " ".join(str(point.get(v) or "").split()) for k, v in
            (("name", "name"), ("district", "daerah"), ("mukim", "mukim"))}
    return {"seen_at": seen_at, "centre_id": int(point["id"]), "state": state, "lat": lat, "lon": lon,
            "people": _count(point.get("mangsa")), "families": _count(point.get("keluarga")),
            **text, "district": text["district"].upper()}


def fetch(now, get=None, out=print):
    """(rows, states that could not be read)"""
    get = get or (lambda url, params: requests.get(url, params=params, headers=HEADERS, timeout=TIMEOUT_S))
    seen_at, rows, failed = now.strftime("%Y-%m-%dT%H:%M:%SZ"), [], []
    for state, n in STATE_IDS.items():
        try:
            r = get(URL, {"a": n, "b": 0})
            r.raise_for_status()
            body = r.json() if r.content.strip() else None  # JKM sends nothing when no centre is open
            points = (body or {}).get("points") or []
            found = [c for c in (clean(p, state, seen_at) for p in points) if c]
        except (requests.RequestException, ValueError, AttributeError, TypeError) as e:
            out(f"::warning::JKM centres in {state} could not be read: {type(e).__name__}")
            failed.append(state)
            continue
        out(f"{state}: {len(found)} open flood centres, {sum(c['people'] or 0 for c in found)} people")
        rows += found
    return rows, failed


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--out", default=str(JKM_DIR))
    p.add_argument("--csv", help="write one plain file instead, for run_files.py")
    a = p.parse_args()
    rows, failed = fetch(datetime.now(timezone.utc))
    if a.csv:
        Path(a.csv).parent.mkdir(parents=True, exist_ok=True)
        pd.DataFrame(rows, columns=COLUMNS).to_csv(a.csv, index=False)
    else:
        write_table(a.out, rows, COLUMNS, "seen_at", KEY)
    sys.exit(1 if len(failed) == len(STATE_IDS) else 0)


if __name__ == "__main__":
    main()

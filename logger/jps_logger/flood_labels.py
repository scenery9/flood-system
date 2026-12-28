"""Marks which high rivers had a reported flood nearby, for a later training test. The app never uses this file.

    python -m jps_logger.flood_labels
"""
import argparse
from datetime import date
from pathlib import Path

import pandas as pd

from .archive import DATA_DIR, day_of, read_archive
from .jkr import distance_km
from .news import APP_STATES, load_stations

MAX_KM = 5.0
QUIET = pd.Timedelta(hours=24)  # a new rise starts after 24 hours below Warning
BEFORE, AFTER = pd.Timedelta(hours=12), pd.Timedelta(hours=48)
MIN_READINGS = 48  # half a day of 15-minute readings
FLOOD, UNKNOWN, NO_FLOOD = "flood", "unknown", "no_flood"
COLUMNS = ["label", "station_code", "station_name", "state", "district", "start", "end", "peak_m", "highest_level",
           "sources", "nearest_km", "evidence"]


def usable(levels, stations):
    s = {x["id"]: x for x in stations}
    df = levels[levels["station_code"].isin(s)].copy()
    for c in ("normal", "alert", "warning", "danger"):
        df[c] = df["station_code"].map({k: v[c] for k, v in s.items()}).astype(float)
    df["at"] = pd.to_datetime(df["observed_at"], utc=True)
    return df[(df["level_m"] < df["danger"] + 4) & (df["level_m"] > df["normal"] - 15)].sort_values(["station_code", "at"])


def rises(df):
    """Each time a river was at Warning or above, from the first to the last such reading."""
    high = df[df["level_m"] >= df["warning"]]
    new = high.groupby("station_code")["at"].diff().isna() | (high.groupby("station_code")["at"].diff() > QUIET)
    g = high.assign(n=new.cumsum()).groupby("n")
    return g.agg(station_code=("station_code", "first"), start=("at", "min"), end=("at", "max"),
                 peak_m=("level_m", "max"), danger=("danger", "first")).reset_index(drop=True)


def read_reports(root):
    """JKM centres and JKR floods as (source, time, lat, lon, district, words)."""
    out = []
    for p in sorted(Path(root, "jkm").rglob("*.csv.gz")):
        for r in pd.read_csv(p).itertuples():
            out.append(("JKM", pd.Timestamp(r.seen_at), r.lat, r.lon, r.district, f"{r.name} ({r.people} people)"))
    jkr = [pd.read_csv(p) for p in sorted(Path(root, "jkr").rglob("*.csv.gz"))]
    if jkr:
        d = pd.concat(jkr, ignore_index=True)
        d = d[(d["type"] == "Flood") & d["lat"].notna() & d["occurred_at"].notna()].drop_duplicates("incident_id", keep="last")
        for r in d.itertuples():
            out.append(("JKR", pd.Timestamp(r.occurred_at), r.lat, r.lon, str(r.district).upper(), f"{r.route_name}"))
    return out


def read_news(root):
    """Only matches that a person marked yes: (station code, time the river was high, distance, link)."""
    out = []
    for name in ("matches.csv", "training_matches.csv"):
        p = Path(root, "news", name)
        if p.exists():
            d = pd.read_csv(p, dtype={"station_code": str, "confirmed": str})
            for r in d[d["confirmed"] == "yes"].itertuples():
                out.append((r.station_code, pd.Timestamp(r.danger_at, tz="Asia/Kuala_Lumpur"), r.distance_km, r.url))
    return out


def label_rises(events, stations, reports, news):
    s, rows = {x["id"]: x for x in stations}, []
    for e in events.itertuples():
        st, found = s[e.station_code], []
        first, last = e.start - BEFORE, e.end + AFTER
        for source, at, lat, lon, _, words in reports:
            if first <= at <= last and (km := distance_km(st["lat"], st["lon"], lat, lon)) <= MAX_KM:
                found.append((km, source, words))
        found += [(km, "News", url) for code, at, km, url in news if code == e.station_code and first <= at <= e.end]
        found.sort()
        rows.append([FLOOD if found else UNKNOWN, e.station_code, st["name"], st["state"], st["district"],
                     f"{e.start:%Y-%m-%dT%H:%M:%SZ}", f"{e.end:%Y-%m-%dT%H:%M:%SZ}", e.peak_m,
                     "danger" if e.peak_m >= e.danger else "warning", "+".join(sorted({f[1] for f in found})),
                     round(found[0][0], 1) if found else None, " | ".join(dict.fromkeys(f[2] for f in found[:5]))])
    return rows


def quiet_days(df, stations, reports, news):
    """Station days below Alert, in a district with no report from the day before to the day after."""
    s = {x["id"]: x for x in stations}
    busy = {(d, day) for _, at, _, _, d, _ in reports for day in _around(at)}
    busy |= {(s[code]["district"], day) for code, at, *_ in news if code in s for day in _around(at)}
    g = df.assign(day=df["at"].dt.tz_convert("Asia/Kuala_Lumpur").dt.date).groupby(["station_code", "day"])
    d = g.agg(n=("level_m", "size"), start=("at", "min"), end=("at", "max"), peak_m=("level_m", "max"),
              alert=("alert", "first")).reset_index()
    d = d[(d["n"] >= MIN_READINGS) & (d["peak_m"] < d["alert"])]
    return [[NO_FLOOD, r.station_code, s[r.station_code]["name"], s[r.station_code]["state"], s[r.station_code]["district"],
             f"{r.start:%Y-%m-%dT%H:%M:%SZ}", f"{r.end:%Y-%m-%dT%H:%M:%SZ}", r.peak_m, "below alert", "", None, ""]
            for r in d.itertuples() if (s[r.station_code]["district"], r.day) not in busy]


def _around(at):
    d = day_of(at)
    return [(pd.Timestamp(d) + pd.Timedelta(days=n)).date() for n in (-1, 0, 1)]


def build(data, training=None):
    data, rows = Path(data), []
    reports, news = read_reports(data / "incidents"), read_news(data / "incidents")
    for root, stations in ((data, load_stations()), (Path(training or data / "training"), None)):
        stations = stations or load_stations(True, root)
        levels, _ = read_archive(root, date.min)
        if not levels:
            continue
        df = usable(pd.DataFrame(levels), stations)
        rows += label_rises(rises(df), stations, reports, news) + quiet_days(df, stations, reports, news)
    return pd.DataFrame(rows, columns=COLUMNS).sort_values(["state", "station_code", "start"])


def summary(labels):
    g = labels.assign(group=labels["state"].isin(APP_STATES).map({True: "Selangor and Melaka", False: "Training states"}))
    return [f"{n}: " + ", ".join(f"{(d['label'] == k).sum()} {k}" for k in (FLOOD, UNKNOWN, NO_FLOOD))
            for n, d in g.groupby("group")]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--data", default=str(DATA_DIR))
    p.add_argument("--training", help="training archive folder (default: training/ inside --data)")
    p.add_argument("--out", help="default: training/flood_labels.csv inside --data")
    a = p.parse_args()
    labels = build(a.data, a.training)
    labels.to_csv(a.out or Path(a.data) / "training" / "flood_labels.csv", index=False, encoding="utf-8")
    print("\n".join(summary(labels)))


if __name__ == "__main__":
    main()

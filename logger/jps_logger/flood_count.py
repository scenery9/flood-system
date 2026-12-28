"""Warning and Danger crossings and flood waves in the training archive, against the target for training.

    python -m jps_logger.flood_count [--data ../data/training]
"""
import argparse
import json
from datetime import date
from pathlib import Path

import pandas as pd

from .flood_labels import summary
from .archive import TRAINING_DIR, read_archive
from .stations_file import thresholds_ok

WAVE_GAP = pd.Timedelta(hours=48)
MAX_STEP = pd.Timedelta(hours=3)
TARGET_WAVES, TARGET_DANGER, TARGET_TEST_WAVE = 3, 50, 20


def crossings(levels, stations, level="danger"):
    limit = {s["station_code"]: s[f"wl_{level}"] for s in stations if thresholds_ok(s)}
    df = pd.DataFrame(levels, columns=["station_code", "observed_at", "level_m"])
    df = df[df["station_code"].isin(limit)].copy()
    df["observed_at"] = pd.to_datetime(df["observed_at"], utc=True)
    df = df.sort_values(["station_code", "observed_at"])
    above = df["level_m"] >= df["station_code"].map(limit)
    g = df.groupby("station_code")
    was_below = ~above.groupby(df["station_code"]).shift(1, fill_value=True).astype(bool)
    close = (df["observed_at"] - g["observed_at"].shift(1)) <= MAX_STEP
    return df[above & was_below & close][["station_code", "observed_at"]].reset_index(drop=True)


def waves(cross, stations):
    state = {s["station_code"]: s["state"] for s in stations}
    df = cross.assign(state=cross["station_code"].map(state)).sort_values(["state", "observed_at"])
    new = df.groupby("state")["observed_at"].diff().isna() | (df.groupby("state")["observed_at"].diff() > WAVE_GAP)
    df["wave"] = new.cumsum()
    return df


def report(levels, stations):
    danger = waves(crossings(levels, stations, "danger"), stations)
    warning = crossings(levels, stations, "warning")
    state = {s["station_code"]: s["state"] for s in stations}
    lines = []
    for st in sorted({s["state"] for s in stations}):
        d = danger[danger["state"] == st]
        w = warning["station_code"].map(state).eq(st).sum()
        lines.append(f"{st}: {w} Warning crossings, {len(d)} Danger crossings in {d['wave'].nunique()} wave(s)")
    sizes = danger.groupby("wave").agg(state=("state", "first"), start=("observed_at", "min"),
                                       crossings=("station_code", "size")).sort_values("start")
    for _, r in sizes.iterrows():
        lines.append(f"  wave from {r['start']:%Y-%m-%d %H:%M} UTC in {r['state']}: {r['crossings']} Danger crossings")
    newest = int(sizes["crossings"].iloc[-1]) if len(sizes) else 0
    ready = len(sizes) >= TARGET_WAVES and len(danger) >= TARGET_DANGER and newest >= TARGET_TEST_WAVE
    lines.append(f"Target: {len(sizes)}/{TARGET_WAVES} waves, {len(danger)}/{TARGET_DANGER} Danger crossings, "
                 f"newest wave {newest}/{TARGET_TEST_WAVE} -> {'ready to train' if ready else 'keep logging'}")
    return lines, ready


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--data", default=str(TRAINING_DIR))
    a = p.parse_args()
    stations = json.loads((Path(a.data) / "stations.json").read_text(encoding="utf-8"))
    levels, _ = read_archive(a.data, date.min)
    for line in report(levels, stations)[0]:
        print(line)
    labels = Path(a.data) / "flood_labels.csv"  # written by flood_labels.py
    if labels.exists():
        print("\n".join(summary(pd.read_csv(labels))))


if __name__ == "__main__":
    main()

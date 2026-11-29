"""Report figures from a run's test_predictions.csv (written by run.py):

1. predicted_vs_actual.png: every test-day forecast against what really happened,
   next hour (t+1) and next 3 hours (t+3). On the grey line = perfect.
2. station_timeline.png: one station's real level through the test days, with the
   1 h and 3 h forecasts drawn at the hour they were for.

    python -m flood_ml.plot_predictions --run output --out ../docs/report/figures

Needs matplotlib (report figures only; the pipeline itself does not use it).
Colours: the dataviz reference palette (blue, orange, aqua), checked with its validator;
orange is below 3:1 on white, so every line is also labelled at its end and dashed.
"""
import argparse
from pathlib import Path

import numpy as np
import pandas as pd

BLUE, ORANGE, AQUA = "#257de0", "#f47230", "#00b894"
INK, MUTED, GRID = "#191919", "#666666", "#e6e6e6"
GLITCH_JUMP_M = 5.0  # the biggest real rise logged is 2.5 m in an hour (Kajang, 26 Nov 2026)


def _style(ax):
    ax.grid(color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    for side in ("left", "bottom"):
        ax.spines[side].set_color(MUTED)
    ax.tick_params(colors=MUTED, labelcolor=MUTED)


def pick_station(preds):
    """The station whose real level moved most over the test days (most to see), among those
    with most hours present and no jump above GLITCH_JUMP_M in one hour (a sensor fault, not a river)."""
    p = preds[preds["horizon_h"] == 3].sort_values("time")
    counts = p.groupby("station_id")["level_m"].count()
    jump = p.groupby("station_id")["level_m"].apply(lambda v: v.diff().abs().max())
    ok = counts[(counts >= 0.8 * counts.max()) & (jump.reindex(counts.index).fillna(0) <= GLITCH_JUMP_M)].index
    return p[p["station_id"].isin(ok)].groupby("station_id")["level_m"].std().idxmax()


def scatter_figure(preds, path):
    import matplotlib.pyplot as plt
    fig, axes = plt.subplots(1, 2, figsize=(10, 4.8))
    for ax, h in zip(axes, (1, 3)):
        p = preds[preds["horizon_h"] == h].dropna(subset=["actual_change_m", "predicted_change_m"])
        a, f = p["actual_change_m"].to_numpy(), p["predicted_change_m"].to_numpy()
        lim = float(np.quantile(np.abs(np.r_[a, f]), 0.999)) * 1.05
        ax.plot([-lim, lim], [-lim, lim], color=MUTED, linewidth=1.5, zorder=1)
        ax.text(lim * 0.95, lim * 0.83, "perfect", color=MUTED, ha="right", fontsize=9)
        ax.scatter(a, f, s=8, color=BLUE, alpha=0.35, linewidths=0, zorder=2)
        mae, base = np.mean(np.abs(f - a)), np.mean(np.abs(a))
        ax.set_title(f"Next {'hour' if h == 1 else '3 hours'} (t+{h})", color=INK, loc="left", fontsize=12)
        ax.text(0.02, 0.97, f"average miss {mae:.3f} m\n'no change' guess {base:.3f} m\n{len(p):,} test hours",
                transform=ax.transAxes, va="top", color=INK, fontsize=9)
        ax.set_xlim(-lim, lim)
        ax.set_ylim(-lim, lim)
        ax.set_aspect("equal")
        ax.set_xlabel("Real change in level (m)", color=MUTED)
        ax.set_ylabel("Forecast change in level (m)", color=MUTED)
        _style(ax)
    fig.suptitle("Forecast vs what really happened, test days (never seen in training)", color=INK, x=0.01,
                 ha="left", fontsize=13)
    fig.tight_layout()
    fig.savefig(path, dpi=200, facecolor="white")
    plt.close(fig)


def timeline_figure(preds, station, path):
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(10, 4.2))
    p = preds[preds["station_id"] == station].copy()
    p["time"] = pd.to_datetime(p["time"], utc=True).dt.tz_convert("Asia/Kuala_Lumpur")
    real = p[p["horizon_h"] == 3].sort_values("time")
    series = [("Real level", real["time"], real["level_m"], BLUE, "-")]
    for h, colour, dash in ((1, AQUA, ":"), (3, ORANGE, "--")):
        q = p[p["horizon_h"] == h].sort_values("time")
        # a forecast made at t is drawn at t+h, the hour it is for
        series.append((f"{h} h forecast", q["time"] + pd.Timedelta(hours=h), q["level_m"] + q["predicted_change_m"],
                       colour, dash))
    for (name, x, y, colour, dash), dy in zip(series, (0, 12, -12)):  # staggered so end labels never overlap
        ax.plot(x, y, color=colour, linestyle=dash, linewidth=2, label=name)
        ax.annotate(name, (x.iloc[-1], y.iloc[-1]), xytext=(6, dy), textcoords="offset points", va="center",
                    color=INK, fontsize=9)
    ax.set_title(f"Station {station}: real level and forecasts, test days", color=INK, loc="left", fontsize=12, pad=28)
    ax.set_ylabel("River level (m)", color=MUTED)
    ax.set_xlabel("Malaysia time", color=MUTED)
    ax.legend(frameon=False, loc="lower left", bbox_to_anchor=(0, 1.0), ncol=3, labelcolor=INK)  # above the plot
    ax.margins(x=0.12)
    _style(ax)
    fig.autofmt_xdate()
    fig.tight_layout()
    fig.savefig(path, dpi=200, facecolor="white")
    plt.close(fig)


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--run", default="output", help="folder with test_predictions.csv (run.py --out)")
    a.add_argument("--out", default="output", help="where the PNGs go")
    a.add_argument("--station", help="station for the timeline (default: the one that moved most)")
    args = a.parse_args()
    preds = pd.read_csv(Path(args.run) / "test_predictions.csv", dtype={"station_id": str})  # keep leading zeros
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    station = args.station or pick_station(preds)
    scatter_figure(preds, out / "predicted_vs_actual.png")
    timeline_figure(preds, str(station), out / "station_timeline.png")
    print(f"Wrote {out / 'predicted_vs_actual.png'} and {out / 'station_timeline.png'} (station {station})")


if __name__ == "__main__":
    main()

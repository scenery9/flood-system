"""Event-based POD, FAR, CSI and Brier skill over replay folders, against "warn when already at the level below".

    python -m flood_ml.warnscore --stations stations_training.json output/wx_dengkil output/wx_jenderam

Sources: He et al. 2026 (doi:10.3390/w18192424), Duan et al. 2026 (doi:10.3390/w18222829), Obeng et al. 2026 (doi:10.5194/nhess-26-5667-2026)
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd

HORIZON_H = 3
MIN_LEAD_H = 1
GAP_H = 6
P_MAIN = 0.5
BELOW = {"warning": "alert", "danger": "warning"}


def onsets(t, level, thr):
    above = level >= thr
    gap = pd.Timedelta(hours=GAP_H)
    return [ti for ti, a in zip(t, above)
            if a and ti - t.iloc[0] >= gap and not above[(t >= ti - gap) & (t < ti)].any()]


def _episodes(times):
    eps, cur = [], []
    for ti in times:
        if cur and ti - cur[-1] > pd.Timedelta(hours=GAP_H):
            eps.append(cur); cur = []
        cur.append(ti)
    return eps + ([cur] if cur else [])


def score(t, level, warn, thr, min_lead_h=MIN_LEAD_H):
    warn = warn & (level < thr)
    wt = t[warn]
    hits, misses, leads = 0, 0, []
    for o in onsets(t, level, thr):
        w = wt[(wt >= o - pd.Timedelta(hours=HORIZON_H)) & (wt <= o - pd.Timedelta(hours=min_lead_h))]
        if len(w):
            hits += 1; leads.append((o - w.min()).total_seconds() / 3600)
        else:
            misses += 1
    reached = t[level >= thr]
    false_alarms = sum(1 for ep in _episodes(list(wt))
                       if not ((reached > ep[0]) & (reached <= ep[-1] + pd.Timedelta(hours=HORIZON_H))).any())
    return {"hits": hits, "misses": misses, "false_alarms": false_alarms, "lead_hours": leads}


def brier_pairs(t, level, chance, thr):
    s = pd.Series(level.to_numpy(), index=t)
    out = []
    for ti, lv, p in zip(t, level, chance):
        if lv < thr and not np.isnan(p):
            fut = s[(s.index > ti) & (s.index <= ti + pd.Timedelta(hours=HORIZON_H))]
            out.append((p, float((fut >= thr).any())))
    return out


def totals(parts):
    h, m, f = (sum(p[k] for p in parts) for k in ("hits", "misses", "false_alarms"))
    div = lambda a, b: None if b == 0 else round(a / b, 3)
    leads = [x for p in parts for x in p["lead_hours"]]
    return {"events": h + m, "hits": h, "misses": m, "false_alarms": f, "POD": div(h, h + m),
            "FAR": div(f, h + f), "CSI": div(h, h + m + f),
            "mean_lead_hours": None if not leads else round(float(np.mean(leads)), 1)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stations", required=True)
    ap.add_argument("--out")
    ap.add_argument("--with-warning", action="store_true", help="also score the (hidden) Warning chance")
    ap.add_argument("runs", nargs="+")
    a = ap.parse_args()
    by_id = {s["id"]: s for s in json.loads(Path(a.stations).read_text(encoding="utf-8"))}
    report = {"rule": {"p_main": P_MAIN, "horizon_h": HORIZON_H, "min_lead_h": MIN_LEAD_H, "gap_h": GAP_H}}
    for lvl in (("warning", "danger") if a.with_warning else ("danger",)):
        parts = {"model": [], "benchmark": []}
        pairs, per_run = [], {}
        for run in a.runs:
            st = by_id[json.loads((Path(run) / "summary.json").read_text())["station"]]
            df = pd.read_csv(Path(run) / "replay.csv")
            t = pd.to_datetime(df["time"], utc=True)
            level, thr = df["level_m"].astype(float), st[lvl]
            chance = df.get(f"chance_3h_{lvl}", pd.Series(np.nan, index=df.index)).astype(float)
            runs = {"model": score(t, level, chance.fillna(0) >= P_MAIN, thr),
                    "benchmark": score(t, level, level >= st[BELOW[lvl]], thr)}
            for k, v in runs.items():
                parts[k].append(v)
            per_run[st["name"]] = runs
            pairs += brier_pairs(t, level, chance, thr)
        res = {k: totals(v) for k, v in parts.items()}
        if pairs:
            p, y = map(np.array, zip(*pairs))
            bs, clim = float(np.mean((p - y) ** 2)), float(np.mean((y.mean() - y) ** 2))
            res["brier"] = {"hours": len(y), "flood_hours": int(y.sum()), "brier": round(bs, 4),
                            "brier_skill": None if clim == 0 else round(1 - bs / clim, 3)}
        res["per_run"] = per_run
        report[lvl] = res
    text = json.dumps(report, indent=2)
    print(text)
    if a.out:
        Path(a.out).write_text(text)


if __name__ == "__main__":
    main()

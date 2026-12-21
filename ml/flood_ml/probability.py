"""Chance of reaching each JPS level in the next 24 h (headline Warning) or 3 h (headline Danger).

XGBoost classifier per level, Platt-scaled on the newest training day, with exact TreeSHAP reasons.
Platt scaling fits p = 1 / (1 + exp(-(a*z + b))) so a stated 30% means about 3 in 10.
"""
import numpy as np
import pandas as pd
import xgboost as xgb

from .ensemble import SEED
from .features import (CYCLE_INPUTS, HISTORY_FEATURES, JUMPINESS_FEATURES, LEVEL_SPANS, NEARBY_FEATURES, PEAK_TARGETS,
                       STORM_RISE, TIDAL_MIN, TIDE)
from .train import INPUT_SETS
from .weather import RAISES_ONLY

HORIZON_H = 24
LEVELS = ("alert", "warning", "danger")
HEADLINE = "warning"
HEADLINE_3H = "danger"
ALERT_CHANCE = 0.5                   # main alert cut-off (Duan et al. 2026, doi:10.3390/w18222829)
LABEL = "reaches_level_24h"
FILL_TARGET = "fill_to_target"
GAP = "gap_to_target_m"   # metres still to climb to the level asked about
TARGET_LEVEL = "target_level"
# One booster learns from all three levels' crossings, calibrated per level (Wilks 2009, doi:10.1002/met.134)
POOL_LEVELS = False  # tried 15 Dec 2026, failed the 3-hour Danger check (docs/development-log.md)
QUESTIONS = {"alert": "Will the river reach Alert (Waspada) within the next {h} hours?",
             "warning": "Will the river reach Warning (Amaran) within the next {h} hours?",
             "danger": "Will the river reach Danger (Bahaya) within the next {h} hours?"}
# Readings shown behind the app's reasons, whatever the model leaned on
INPUTS_NOW = ["consecutive_wet_hours", "wet_hours_24h", "rain_sum_1h", "rain_sum_3h", "rain_sum_6h",
              "rain_sum_24h", "rain_sum_72h", "api_7d", "level_change_1h", "level_change_2h", "level_change_3h",
              "up_level_change_3h", "up_rain_sum_6h", "fc_rain_next_3h", "fc_rain_day1_mm",
              "fc_rain_prob_day1", "fc_rain_total_3d", "met_warning_level", TIDE]
MYT = "Asia/Kuala_Lumpur"
PARAMS = {"objective": "binary:logistic", "max_depth": 3, "eta": 0.05, "lambda": 5.0,
          "min_child_weight": 10, "subsample": 0.8, "colsample_bytree": 0.9, "seed": SEED}
ROUNDS = 200
RAISES = set(RAISES_ONLY) | set(HISTORY_FEATURES) | set(JUMPINESS_FEATURES) | set(NEARBY_FEATURES) | {FILL_TARGET, STORM_RISE,
    "rain_sum_1h", "rain_sum_3h", "rain_sum_6h", "rain_sum_24h", "rain_sum_72h", "up_rain_sum_3h", "up_rain_sum_6h"}
LOWERS = {GAP}
# Lets the chance models tell tide crossings from storm crossings (tried 15 Dec 2026, see development-log.md)
# Each river's typical storm rise as an extra flood-chance input (tried 20 Dec 2026, development-log.md)
USE_STORM_RISE = False
USE_TIDE = False  # off 15 Dec 2026: helped tide crossings, hurt storm floods
# Tide-timing inputs only at tidal rivers for these chance horizons (19 Dec 2026, development-log.md)
GATE_CYCLE_HORIZONS = (3,)
MIN_EVENTS = 20   # fewer crossings than this marks the chance unreliable
# Platt needs enough crossings (Niculescu-Mizil & Caruana 2005, doi:10.1145/1102351.1102430), so calibrate on the
# newest days that together hold MIN_EVENTS, up to this many. One quiet day swung every chance (20 Dec 2026).
CALIB_MAX_DAYS = 7
EPS = 1e-6


def with_fill(feats, level):
    span = feats[LEVEL_SPANS[level]]
    out = feats.copy()
    out[FILL_TARGET] = (feats["level_above_normal"] / span).where(span > 0)
    out[GAP] = (span - feats["level_above_normal"]).where(span > 0)
    return out


def gate_cycle(rows, horizon_h):
    """Empties the tide-timing inputs at rivers that do not follow the tide, for GATE_CYCLE_HORIZONS only."""
    if horizon_h not in GATE_CYCLE_HORIZONS or TIDE not in rows:
        return rows
    out = rows.copy()
    tidal = out[TIDE] >= TIDAL_MIN
    for col in CYCLE_INPUTS:
        if col in out:
            out[col] = out[col].where(tidal)
    return out


def add_label(feats, level="alert", horizon_h=HORIZON_H):
    """Rows below `level` now, labelled 1 if the river reaches it within `horizon_h` hours."""
    f = with_fill(feats, level)
    rise = f[PEAK_TARGETS[horizon_h]]
    rows = f[(f[FILL_TARGET] < 1.0) & rise.notna()].copy()
    rows[LABEL] = ((rows["level_above_normal"] + rows[PEAK_TARGETS[horizon_h]])
                   >= rows[LEVEL_SPANS[level]]).astype(int)
    rows[TARGET_LEVEL] = level
    return rows


def _logit(p):
    p = np.clip(p, EPS, 1 - EPS)
    return np.log(p / (1 - p))


def _sigmoid(z):
    return 0.5 * (1.0 + np.tanh(0.5 * np.asarray(z, float)))  # same curve, never overflows


def platt(z, y, iters=100):
    """(a, b) minimising log loss of sigmoid(a*z + b).

    Uses Platt's smoothed targets, (N+ + 1)/(N+ + 2) and 1/(N- + 2) instead of 1 and 0, so a day
    where the model already separates floods perfectly cannot push a and b to infinity. Newton
    steps are halved until the loss drops (Lin, Lin & Weng 2007, doi:10.1007/s10994-007-5018-6).
    """
    z, y = np.asarray(z, float), np.asarray(y, float)
    pos, neg = y.sum(), len(y) - y.sum()
    t = np.where(y > 0.5, (pos + 1) / (pos + 2), 1 / (neg + 2))

    def loss(a, b):
        f = a * z + b  # log(1 + e^f) - t*f, written to stay finite for large |f|
        return float(np.sum(np.logaddexp(0, f) - t * f) + 5e-4 * (a - 1) ** 2)

    a, b = 1.0, 0.0
    cur = loss(a, b)
    for _ in range(iters):
        p = _sigmoid(a * z + b)
        w = p * (1 - p) + 1e-12
        g = np.array([np.sum((p - t) * z) + 1e-3 * (a - 1), np.sum(p - t)])
        h = np.array([[np.sum(w * z * z) + 1e-3, np.sum(w * z)], [np.sum(w * z), np.sum(w) + 1e-12]])
        step = np.linalg.solve(h, g)
        size = 1.0
        while size > 1e-10 and loss(a - size * step[0], b - size * step[1]) > cur + 1e-4 * size * float(g @ step) * -1:
            size /= 2
        if size <= 1e-10:
            break
        a, b = a - size * step[0], b - size * step[1]
        new = loss(a, b)
        if abs(cur - new) < 1e-10 or np.max(np.abs(size * step)) < 1e-8:
            break
        cur = new
    return float(a), float(b)


def brier(p, y):
    return float(np.mean((np.asarray(p, float) - np.asarray(y, float)) ** 2))


def auc(p, y):
    p, y = np.asarray(p, float), np.asarray(y, bool)
    pos, neg = int(y.sum()), int((~y).sum())
    if pos == 0 or neg == 0:
        return None
    r = pd.Series(p).rank(method="average").to_numpy()
    return float((r[y].sum() - pos * (pos + 1) / 2) / (pos * neg))


def reliability(p, y, edges=(0, 0.1, 0.3, 0.6, 1.0001)):
    p, y = np.asarray(p, float), np.asarray(y, float)
    out = []
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (p >= lo) & (p < hi)
        out.append({"band": f"{round(100 * lo)}-{min(100, round(100 * hi))}%", "rows": int(m.sum()),
                    "stated": round(float(p[m].mean()), 3) if m.any() else None,
                    "happened": round(float(y[m].mean()), 3) if m.any() else None})
    return out


class ChanceModel:
    def __init__(self, booster, features, a, b, input_set, calibration, level="alert", horizon_h=HORIZON_H):
        self.booster, self.features, self.a, self.b = booster, list(features), a, b
        self.input_set, self.calibration, self.level, self.horizon_h = input_set, calibration, level, horizon_h

    @staticmethod
    def _fit_booster(rows, features):
        mono = "(" + ",".join("1" if f in RAISES else "-1" if f in LOWERS else "0" for f in features) + ")"
        return xgb.train(PARAMS | {"monotone_constraints": mono},
                         xgb.DMatrix(rows[features], label=rows[LABEL]), ROUNDS)

    @staticmethod
    def _split_days(rows, n, horizon_h=HORIZON_H):
        """Older rows whose outcome window reaches the newest n days are dropped."""
        day = rows["time"].dt.tz_convert(MYT).dt.normalize()
        days = sorted(day.unique())
        if len(days) <= n:
            return None, None
        first = days[-n]
        older = rows[(rows["time"] + pd.Timedelta(hours=horizon_h) < first.tz_convert("UTC"))]
        return older, rows[day >= first]

    @staticmethod
    def _input_sets(rows, candidates, extra):
        sets = {}
        for name, cols in (candidates or INPUT_SETS).items():
            cols = [c for c in [*cols, *extra] if c in rows and rows[c].notna().any()]
            if cols and tuple(cols) not in {tuple(v) for v in sets.values()}:
                sets[name] = cols
        return sets

    @classmethod
    def _split_calib(cls, rows, horizon_h):
        """Newest days that together hold at least MIN_EVENTS crossings, at most CALIB_MAX_DAYS."""
        day = rows["time"].dt.tz_convert(MYT).dt.normalize()
        days = sorted(day.unique())
        n = 1
        while n < min(CALIB_MAX_DAYS, len(days) - 1) and rows.loc[day >= days[-n], LABEL].sum() < MIN_EVENTS:
            n += 1
        return cls._split_days(rows, n, horizon_h)

    @classmethod
    def _choose(cls, fit_rows, sets, horizon_h):
        """Input set with the best Brier score on the newest training day. Returns (name, scores, events)."""
        scores = {}
        inner, check = cls._split_days(fit_rows, 1, horizon_h)
        if inner is not None and len(inner) >= 200 and inner[LABEL].nunique() == 2 and check[LABEL].nunique() == 2:
            # Platt is fitted on the check day itself, which gives every candidate the same small optimism
            for name, cols in sets.items():
                bst = cls._fit_booster(inner, cols)
                z = bst.predict(xgb.DMatrix(check[cols]), output_margin=True)
                a, b = platt(z, check[LABEL])
                scores[name] = brier(_sigmoid(a * z + b), check[LABEL])
        # Too few crossings on the check day to tell input sets apart: keep the default, so a lucky
        # win cannot switch the inputs (river jumpiness, 14 Dec 2026: 0.0004 vs 0.0005, docs/development-log.md)
        choice_events = int(check[LABEL].sum()) if scores else 0
        chosen = scores if choice_events >= MIN_EVENTS else {}
        name = min(chosen, key=lambda n: (chosen[n], list(sets).index(n))) if chosen else "measured level + rain"
        return (name if name in sets else next(iter(sets))), scores, choice_events

    @classmethod
    def fit_shared(cls, pooled, candidates=None, horizon_h=HORIZON_H):
        """One booster trained on every level's rows older than the newest day, or None."""
        sets = cls._input_sets(pooled, candidates, [FILL_TARGET, GAP] + ([TIDE] if USE_TIDE else []) + ([STORM_RISE] if USE_STORM_RISE else []))
        fit_rows, calib = cls._split_days(pooled, 1, horizon_h)
        if fit_rows is None or len(fit_rows) < 200 or fit_rows[LABEL].nunique() < 2:
            return None
        name, scores, events = cls._choose(fit_rows, sets, horizon_h)
        return {"booster": cls._fit_booster(fit_rows, sets[name]), "cols": sets[name], "name": name,
                "scores": scores, "choice_events": events, "fit_rows": fit_rows, "calib": calib}

    @classmethod
    def fit(cls, labelled, candidates=None, level="alert", horizon_h=HORIZON_H, shared=None):
        """Chooses inputs by Brier score on the newest day, then calibrates on that day.

        With `shared` (from fit_shared), the shared booster is calibrated on this level's rows only."""
        labelled = gate_cycle(labelled, horizon_h)
        if shared is not None:
            fit_rows = shared["fit_rows"][shared["fit_rows"][TARGET_LEVEL] == level]
            calib = shared["calib"][shared["calib"][TARGET_LEVEL] == level]
            if calib[LABEL].nunique() < 2 or fit_rows[LABEL].nunique() < 2:
                return None
            bst, cols, name = shared["booster"], shared["cols"], shared["name"]
            scores, choice_events = shared["scores"], shared["choice_events"]
        else:
            sets = cls._input_sets(labelled, candidates, [FILL_TARGET] + ([TIDE] if USE_TIDE else []) + ([STORM_RISE] if USE_STORM_RISE else []))
            fit_rows, calib = cls._split_calib(labelled, horizon_h)
            if fit_rows is None or len(fit_rows) < 200 or calib[LABEL].nunique() < 2 or fit_rows[LABEL].nunique() < 2:
                return None
            name, scores, choice_events = cls._choose(fit_rows, sets, horizon_h)
            cols = sets[name]
            bst = cls._fit_booster(fit_rows, cols)
        zc = bst.predict(xgb.DMatrix(calib[cols]), output_margin=True)
        a, b = platt(zc, calib[LABEL])
        pc = _sigmoid(a * zc + b)
        base_rate = float(fit_rows[LABEL].mean())
        events = int(calib[LABEL].sum())
        info = {"day": str(calib["time"].dt.tz_convert(MYT).min().date()),
                "days": int(calib["time"].dt.tz_convert(MYT).dt.normalize().nunique()), "rows": int(len(calib)),
                "events": events, "brier": round(brier(pc, calib[LABEL]), 4),
                "brier_climatology": round(brier(np.full(len(calib), base_rate), calib[LABEL]), 4),
                "auc": None if auc(pc, calib[LABEL]) is None else round(auc(pc, calib[LABEL]), 3),
                "base_rate": round(base_rate, 4),
                # stated chance vs what happened, on the same day Platt was fitted (so a little kind)
                "reliability": reliability(pc, calib[LABEL]), "input_scores_brier": {k: round(v, 4) for k, v in scores.items()},
                "input_choice_events": choice_events, "shared_levels": shared is not None,
                "trained_on_rows": len(shared["fit_rows"]) if shared else len(fit_rows),
                "reliable": events >= MIN_EVENTS}
        return cls(bst, cols, a, b, name, info, level, horizon_h)

    def predict(self, rows):
        rows = gate_cycle(rows, self.horizon_h)
        z = self.booster.predict(xgb.DMatrix(rows[self.features]), output_margin=True)
        return _sigmoid(self.a * z + self.b)

    def contributions(self, rows):
        """Log-odds contributions after calibration. Each row sums to logit(predict())."""
        rows = gate_cycle(rows, self.horizon_h)
        c = self.booster.predict(xgb.DMatrix(rows[self.features]), pred_contribs=True)
        c = c * self.a
        c[:, -1] += self.b
        return c

    def describe(self):
        return {"question": QUESTIONS[self.level].format(h=self.horizon_h), "level": self.level,
                "horizon_hours": self.horizon_h,
                "type": ("XGBoost classifier shared by all levels" if self.calibration.get("shared_levels") else
                         "XGBoost classifier") + " + Platt calibration (exact TreeSHAP in log-odds)",
                "input_set": self.input_set, "inputs": len(self.features),
                "platt_a": round(self.a, 4), "platt_b": round(self.b, 4), "calibration": self.calibration}


class FloodChance:
    def __init__(self, models, horizon_h=HORIZON_H, headline_level=None):
        self.models = models  # None for a level with too few crossings
        self.horizon_h = horizon_h
        self.headline_level = headline_level or (HEADLINE_3H if horizon_h == 3 else HEADLINE)

    @classmethod
    def fit(cls, feats, horizon_h=HORIZON_H, headline_level=None, pool=None):
        labelled = {lv: gate_cycle(add_label(feats, lv, horizon_h), horizon_h) for lv in LEVELS}
        shared = None
        if POOL_LEVELS if pool is None else pool:
            shared = ChanceModel.fit_shared(pd.concat(labelled.values(), ignore_index=True), horizon_h=horizon_h)
            if shared is None:
                return cls({lv: None for lv in LEVELS}, horizon_h, headline_level)
        return cls({lv: ChanceModel.fit(rows, level=lv, horizon_h=horizon_h, shared=shared)
                    for lv, rows in labelled.items()}, horizon_h, headline_level)

    @property
    def headline(self):
        """The headline level, or the nearest lower one that has a model."""
        order = LEVELS[:LEVELS.index(self.headline_level) + 1][::-1]
        return next((lv for lv in order if self.models.get(lv) is not None), None)

    def __bool__(self):
        return self.headline is not None

    def describe(self):
        h = self.headline
        head = self.models[h].describe() if h else {}
        return {"question": QUESTIONS[h].format(h=self.horizon_h) if h else None, "headline_level": h,
                "horizon_hours": self.horizon_h,
                "type": head.get("type"), "input_set": head.get("input_set"),
                "calibration": head.get("calibration"),
                "levels": {lv: (m.describe() if m is not None else None) for lv, m in self.models.items()}}


def _value(r, f):
    v = r[f].iloc[0] if f in r else np.nan
    return None if pd.isna(v) else round(float(v), 3)


def chance_entries(model, feats_now, stations_by_id):
    """{station id: flood_chance block for forecast.json} from each station's latest row."""
    if isinstance(model, ChanceModel):
        model = FloodChance({model.level: model}, model.horizon_h, model.level)
    head = model.headline
    out = {}
    for sid, row in feats_now.groupby("station_id"):
        r = row.iloc[[-1]]
        if pd.isna(r["level_above_normal"].iloc[0]):
            continue
        levels, raw, contrib = {}, {}, {}
        for lv in LEVELS:
            span = r[LEVEL_SPANS[lv]].iloc[0] if LEVEL_SPANS[lv] in r else np.nan
            if pd.isna(span) or span <= 0:
                continue
            already = float(r["level_above_normal"].iloc[0]) >= float(span)
            m = model.models.get(lv)
            p = None
            if not already and m is not None:
                rf = gate_cycle(with_fill(r, lv), m.horizon_h)
                p = float(m.predict(rf)[0])
                raw[lv] = p
                if lv == head:
                    contrib[lv] = (m, rf, m.contributions(rf)[0])
            levels[lv] = {"already": already, "chance": p}
        # A river must pass the lower level first, so cap each chance by the one below
        below = 1.0
        for lv in LEVELS:
            e = levels.get(lv)
            if e is None:
                continue
            if e["already"]:
                below = 1.0
            elif e["chance"] is not None:
                e["chance"] = round(min(e["chance"], below), 4)
                below = e["chance"]
        h = levels.get(head) if head else None
        entry = {"horizon_hours": model.horizon_h, "headline_level": head,
                 "already": bool(h and h["already"]), "chance": h["chance"] if h else None,
                 "levels": levels, "base_logodds": None, "factors": [], "capped": False,
                 "inputs_now": {f: _value(r, f) for f in INPUTS_NOW}}
        if head in contrib:
            m, rf, c = contrib[head]
            entry["base_logodds"] = round(float(c[-1]), 4)
            entry["capped"] = bool(h["chance"] < round(raw[head], 4))
            fs = [{"feature": f, "value": _value(rf, f), "impact_logodds": round(float(v), 4)}
                  for f, v in zip(m.features, c[:-1])]
            entry["factors"] = sorted(fs, key=lambda x: -abs(x["impact_logodds"]))
        out[sid] = entry
    return out

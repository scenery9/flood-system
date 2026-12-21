"""Open-Meteo rain, 72 h ahead. Backfilled rows set issued_at = valid_at - N days, so training never sees the future.

prob_pct is the share of models forecasting a wet hour, computed the same way live and in backfill.
"""
import math
from datetime import datetime, timedelta, timezone

import requests

FORECAST_URL = "https://api.open-meteo.com/v1/forecast"
PREVIOUS_RUNS_URL = "https://previous-runs-api.open-meteo.com/v1/forecast"
# Models available both live and in the Previous Runs API
MODELS = ("ecmwf_ifs025", "gfs_seamless", "icon_seamless", "jma_seamless",
          "gem_seamless", "cma_grapes_global", "ukmo_seamless", "meteofrance_seamless")
WET_HOUR_MM = 0.1      # ECMWF's wet-hour threshold
HOURS_AHEAD = 72
LEAD_DAYS = (1, 2, 3)
CELL_DEG = 0.1         # stations closer than this share one request
CHUNK = 40
HEADERS = {"User-Agent": "fyp-flood-logger (student project; reads public forecasts every 6 h)"}
TIMEOUT_S = 60
COLUMNS = ["station_code", "issued_at", "valid_at", "precip_mm", "prob_pct", "n_models", "om_prob_pct"]
FMT = "%Y-%m-%dT%H:%M:%SZ"


def cells(stations):
    out = {}
    for s in stations:
        if s.get("lat") is None or s.get("lon") is None:
            continue
        key = (round(round(s["lat"] / CELL_DEG) * CELL_DEG, 2), round(round(s["lon"] / CELL_DEG) * CELL_DEG, 2))
        out.setdefault(key, []).append(s["id"])
    return out


def _get(url, params, session):
    s = session or requests
    r = s.get(url, params=params, headers=HEADERS, timeout=TIMEOUT_S)
    if r.status_code >= 300:
        raise RuntimeError(f"Open-Meteo refused the request: HTTP {r.status_code} {r.text[:300]}")
    data = r.json()
    return data if isinstance(data, list) else [data]


def _chunks(keys):
    keys = list(keys)
    for i in range(0, len(keys), CHUNK):
        yield keys[i:i + CHUNK]


def _where(keys):
    return {"latitude": ",".join(f"{k[0]:.2f}" for k in keys),
            "longitude": ",".join(f"{k[1]:.2f}" for k in keys)}


def summarise_hour(values):
    vals = [v for v in values if v is not None and not (isinstance(v, float) and math.isnan(v)) and v >= 0]
    if not vals:
        return None
    wet = sum(1 for v in vals if v >= WET_HOUR_MM)
    return round(sum(vals) / len(vals), 2), round(100.0 * wet / len(vals)), len(vals)


def _utc(text):
    return datetime.strptime(text, "%Y-%m-%dT%H:%M").replace(tzinfo=timezone.utc)


def live_rows(models_payload, prob_payload, cell_map, issued_at):
    out = []
    issued = issued_at.strftime(FMT)
    for (key, ids), mp, pp in zip(cell_map.items(), models_payload, prob_payload or [None] * len(cell_map)):
        h = mp["hourly"]
        om = {}
        if pp is not None:
            om = dict(zip(pp["hourly"]["time"], pp["hourly"].get("precipitation_probability") or []))
        for i, t in enumerate(h["time"]):
            valid = _utc(t)
            if not issued_at < valid <= issued_at + timedelta(hours=HOURS_AHEAD):
                continue
            s = summarise_hour([h.get(f"precipitation_{m}", [None] * len(h["time"]))[i] for m in MODELS])
            if s is None:
                continue
            for sid in ids:
                out.append({"station_code": sid, "issued_at": issued, "valid_at": valid.strftime(FMT),
                            "precip_mm": s[0], "prob_pct": s[1], "n_models": s[2], "om_prob_pct": om.get(t)})
    return out


def fetch_live(stations, now=None, session=None):
    now = (now or datetime.now(timezone.utc)).replace(minute=0, second=0, microsecond=0)
    cell_map = cells(stations)
    rows = []
    for keys in _chunks(cell_map):
        part = {k: cell_map[k] for k in keys}
        base = {**_where(keys), "forecast_days": 4, "timezone": "GMT"}
        mp = _get(FORECAST_URL, {**base, "hourly": "precipitation", "models": ",".join(MODELS)}, session)
        pp = _get(FORECAST_URL, {**base, "hourly": "precipitation_probability"}, session)
        rows += live_rows(mp, pp, part, now)
    return rows


def backfill_rows(payload, cell_map, start, end):
    out = []
    for (key, ids), p in zip(cell_map.items(), payload):
        h = p["hourly"]
        for i, t in enumerate(h["time"]):
            valid = _utc(t)
            if not start <= valid < end:
                continue
            for n in LEAD_DAYS:
                s = summarise_hour([h.get(f"precipitation_previous_day{n}_{m}", [None] * len(h["time"]))[i]
                                    for m in MODELS])
                if s is None:
                    continue
                issued = (valid - timedelta(days=n)).strftime(FMT)
                for sid in ids:
                    out.append({"station_code": sid, "issued_at": issued, "valid_at": valid.strftime(FMT),
                                "precip_mm": s[0], "prob_pct": s[1], "n_models": s[2], "om_prob_pct": None})
    return out


def fetch_backfill(stations, start, end, session=None):
    cell_map = cells(stations)
    rows = []
    hourly = ",".join(f"precipitation_previous_day{n}" for n in LEAD_DAYS)
    for keys in _chunks(cell_map):
        part = {k: cell_map[k] for k in keys}
        params = {**_where(keys), "hourly": hourly, "models": ",".join(MODELS), "timezone": "GMT",
                  "start_date": start.strftime("%Y-%m-%d"),
                  "end_date": (end - timedelta(seconds=1)).strftime("%Y-%m-%d")}
        rows += backfill_rows(_get(PREVIOUS_RUNS_URL, params, session), part, start, end)
    return rows

"""Water-level forecast scores (MAE, RMSE, NSE, Willmott d, PI, bias, peak error).

Sources: Corona & Hogue 2025 (doi:10.5194/hess-29-2521-2025), Nash & Sutcliffe 1970 for NSE,
Lomboli et al. 2026 (doi:10.1038/s41598-026-51831-1) for PI against "no change".
"""
import numpy as np
import pandas as pd

NAMES = {
    "mae_m": "MAE (m)",
    "rmse_m": "RMSE (m)",
    "nse": "NSE",
    "willmott_d": "Willmott d",
    "persistence_index": "Persistence index",
    "bias_m": "Bias (m)",
    "peak_error_m": "Peak error (m)",
}


def _f(v):
    return None if v is None or not np.isfinite(v) else float(v)


def forecast_metrics(pred_change, rows, target):
    """pred_change: predicted change in level by the target time, one per row.
    rows: feature rows with station_id, time, river_level_m and the target column
    (the real change). Returns the metrics above (None where undefined)."""
    now = rows["river_level_m"].to_numpy(float)
    actual = now + rows[target].to_numpy(float)
    pred = now + np.asarray(pred_change, float)
    n = len(actual)
    if n == 0:
        return {k: None for k in NAMES} | {"rows": 0}
    err = pred - actual
    sse = float(np.sum(err ** 2))
    station = rows["station_id"].to_numpy()
    # Each station's own mean, because every station reads from its own datum
    mean_obs = pd.Series(actual).groupby(station).transform("mean").to_numpy()
    dev_obs = actual - mean_obs
    sst = float(np.sum(dev_obs ** 2))
    agree = float(np.sum((np.abs(pred - mean_obs) + np.abs(dev_obs)) ** 2))
    ssp = float(np.sum((actual - now) ** 2))  # error of "no change"

    peaks = []
    frame = pd.DataFrame({"s": station, "a": actual, "e": np.abs(err)})
    for _, g in frame.groupby("s"):
        peaks.append(g["e"].to_numpy()[int(np.argmax(g["a"].to_numpy()))])

    return {
        "rows": int(n),
        "mae_m": float(np.mean(np.abs(err))),
        "rmse_m": float(np.sqrt(sse / n)),
        "nse": _f(1 - sse / sst) if sst > 0 else None,
        "willmott_d": _f(1 - sse / agree) if agree > 0 else None,
        "persistence_index": _f(1 - sse / ssp) if ssp > 0 else None,
        "bias_m": float(np.mean(err)),
        "peak_error_m": float(np.mean(peaks)),
    }

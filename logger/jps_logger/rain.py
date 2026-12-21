"""Rain per interval from todayRainfall, because hourlyRainfall is a rolling total that would count rain four times."""
import numpy as np
import pandas as pd

MAX_GAP = pd.Timedelta(minutes=75)


def increments(rain):
    """Empty for the first reading, after a gap over 75 minutes, or when the day total drops."""
    df = rain.copy()
    df["observed_at"] = pd.to_datetime(df["observed_at"], utc=True)
    df = df.sort_values(["station_code", "observed_at"])
    local_day = df["observed_at"].dt.tz_convert("Asia/Kuala_Lumpur").dt.date
    g = df.groupby("station_code", sort=False)
    prev_total = g["today_mm"].shift(1)
    prev_time = g["observed_at"].shift(1)
    prev_day = local_day.groupby(df["station_code"], sort=False).shift(1)
    same_day = local_day == prev_day
    inc = np.where(same_day, df["today_mm"] - prev_total, df["today_mm"])
    ok = (df["observed_at"] - prev_time <= MAX_GAP) & df["today_mm"].notna() & (inc >= 0)
    df["rainfall_mm"] = np.where(ok, inc, np.nan)
    return df

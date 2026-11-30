# How the flood prediction model works

A short guide to the forecasting pipeline in `ml/flood_ml/`, with the technical terms explained.
Why each input and choice is backed: [literature.md](literature.md). Sources: [references.md](references.md).

**Time notation.** *t* = the latest hourly reading ("now"). *t-3* = 3 hours ago. *t+1* = 1 hour from now.

## 1. Clean the readings (`features.py`, `clean_readings`)

The JPS logger records river level and rain about every 15 minutes. Before training:

- JPS fault codes (-9999 offline, -8888 estimated) become "missing".
- **Glitches** are removed: a fake 0.00 m between normal readings, and **isolated spikes**, where one
  reading jumps away and straight back (32.77 → 15.97 → 32.74).
- Readings become **one row per station per hour**. Gaps of up to 2 hours are filled by a straight
  line between the readings either side.

The raw readings are never changed. Only the training copy is cleaned.

## 2. Build the inputs, called "features" (`build_features`)

Every feature at hour *t* uses only readings at or before *t*. The model can never see the future.
Using future data by mistake is called **data leakage**, and tests check that it cannot happen.

| Group | Inputs |
|---|---|
| River level now | Level above the station's JPS Normal level |
| Recent change | Level at *t* minus level at *t-1*, *t-2*, *t-3*: how fast the river is moving |
| Longer level history | Level at *t* minus level at *t-6*, *t-9* … *t-24* (or up to *t-36*), every 3 hours |
| Tide / daily cycle | What the river did in the 3 hours after the same moment 12 h ago (about one tide) and 25 h ago (about one lunar day) |
| Rain | Rain totals over the last 1, 3, 6, 24 and 72 h |
| Rain history | Wet hours in the last 24 h, current run of rainy hours, wet days in the last 3, and **API** |
| Upstream | Average level change and rain at the stations upstream (from `stations.json`) |
| Weather forecast | Open-Meteo and MET Malaysia rain forecast for the next 1-3 days |

The MET Malaysia rain radar and 3-hour nowcast on the app's Weather page are **not** model inputs. They are pictures
for people to look at, with no data the model can read.

**API (antecedent precipitation index):** rain over the last 7 days, where each older day counts
0.85 times as much as the day after it. It measures how soaked the ground already is: wet ground
sends more rain into the river.

## 3. What the model predicts (the "targets")

| Forecast | Target | Shown as |
|---|---|---|
| Next hour (t+1) | Level at *t+1* minus level at *t* | `next_1h` in `forecast.json` |
| Next 3 hours (t+3) | Level at *t+3* minus level at *t* | the main forecast in the app |
| 24 h flood chance | Does the highest level in the next 24 h reach Alert / Warning / Danger? | `flood_chance` (%) |

The model predicts the **change**, then adds it to the current level. This works for every station
even though each gauge measures from its own zero point (one reads 2 m on a normal day, another 20 m).

## 4. The model (`ensemble.py`)

- **Tree ensemble.** Four tree-based models: **XGBoost**, **LightGBM** and **CatBoost** (three kinds of
  *gradient boosting*: many small decision trees, each one correcting the errors of the trees before
  it) and a **random forest** (many trees trained on random samples, averaged).
- **Weights.** Each model is scored on the newest training days. Its weight is 1 / its error, so
  better models count more. If one model alone beats the weighted average, it is used on its own.
- **Direct strategy.** A separate copy is trained for each horizon: one for *t+1*, one for *t+3*.
  The alternative, the *recursive* strategy, predicts *t+1*, feeds that back in to get *t+2*, and so
  on, so small errors pile up. Why direct was chosen: [literature.md](literature.md), "Why two trained
  models".
- **Monotone rule.** More forecast rain may only raise the forecast, never lower it. This is enforced
  inside every tree.

## 5. Choosing inputs fairly (`train.py`)

- **Time split.** The oldest 80% of hours train the model. The newest 20% test it, and the model never
  sees them while training. Splitting by time (not at random) is how the model will be used: trained
  on the past, predicting the future.
- **Rolling-origin validation.** Inside the training part, each of the newest few days is predicted by
  a model trained only on the days before it. Every input set is scored this way: measured level + rain,
  + rain history, + level history to 24 h, + level history to 36 h, + rain forecast.
- **Flood-first rule** (`scoring.py`). The set with the lowest error in **high water** (river at least
  half-way from Normal to Alert) wins, as long as its overall error is not clearly worse.
- **Residual correction** (`residual.py`). An optional small extra model that adjusts the forecast
  using rain history and the forecast. Its strength (alpha) is set on validation. When it does not
  help, alpha = 0 and the forecast is exactly the base model's.

The choice is made again on every run, so it can change as more days are logged. On the logs to
28 Nov 2026: *t+3* uses measured level + rain (no forecast); *t+1* uses measured + rain history + level history
to 24 h. Measured rain (station and upstream) is in every set, so both models always train on it;
only the rain *forecast* has not yet earned a place.

## 6. What each forecast contains (`predict.py` → `forecast.json`)

- **Predicted level** for *t+3*, and for *t+1* under `next_1h` (the app shows it under the Now → Later boxes and reads it aloud).
- **Band** (low to high): plus or minus the error size that covered 80% of test errors.
- **Reasons (SHAP values).** How many metres each input pushed the forecast up or down, for example
  "rose 0.4 m in the last 3 h: +0.12 m". For tree models these are exact (*TreeSHAP*): base value +
  all reasons = the forecast, and a test checks it.
- **Flood chance** for the next 24 h, **calibrated**: a stated 40% should happen about 40% of the time.
- **Rain outlook** for the next 3 days, as the model saw it.
- **Digital signature** (Ed25519, `sign.py`). The app ignores an unsigned or altered file.

## 6b. Flood chance near you, from past readings (`history_chance.py`)

Until the trained flood-chance model is published live, the app shows a chance counted straight
from the logged JPS readings. For each river and each **fill band** (how far the river is from
Normal up to Danger: below Normal, 0-25%, 25-50%, 50-75%, 75-100%) and **3-hour trend** (rising,
steady, falling), it counts the past hours and how many reached **Danger** within 24 hours.
Chance = reached / hours. The river's own history is used when it has at least 30 hours in that
cell, otherwise all rivers together. For a place, the app takes every river gauge within 10 km and
shows the most likely one. Limits: 11 days of logs; neighbouring hours are not independent; it says
"a river near you reaches Danger", not "your street floods" (that needs flood maps).

## 7. How the forecast is scored (`metrics.py`)

| Score | Meaning |
|---|---|
| MAE | Average size of a miss, in metres |
| RMSE | Like MAE, but big misses count extra |
| NSE (Nash-Sutcliffe efficiency) | 1 = perfect; 0 = no better than guessing the station's usual level; below 0 = worse |
| Willmott's d | 0 to 1: how closely the forecast line follows the real line |
| PI (persistence index) | 1 = perfect; 0 = no better than "the river stays where it is". The hardest test for short forecasts |
| Bias / peak error | Whether forecasts run high or low; how badly the highest point is missed |

Two simple guesses are the baselines: **no change** (*persistence*: the level stays as it is now) and
the **straight-line trend** (the slope of the last 4 hours, carried forward).

**Results on the real logs** (140 stations, readings to 28 Nov 2026, test = newest 20% of hours):

| | Model MAE | No change MAE | Straight-line MAE | PI |
|---|---|---|---|---|
| *t+1* | 0.085 m | 0.137 m | 0.158 m | 0.28 |
| *t+3* | 0.198 m | 0.337 m | 0.506 m | 0.40 |

## Run it

```
cd ml
python -m flood_ml.run --practice                    # made-up data, to try it
python -m flood_ml.run --stations stations_training.json --readings readings.csv --weather ../data/forecast
```

Outputs in `ml/output/`: `metrics.json` (scores; the *t+1* model under `next_1h`), `forecast.json`,
`model/` (the *t+3* model) and `next_1h/model/` (the *t+1* model).
`test_predictions.csv` holds every test-hour forecast next to what happened. Report charts from it:

```
python -m flood_ml.plot_predictions --run output --out ../docs/report/figures
```

- `predicted_vs_actual.png`: forecast change against real change, 1 h and 3 h (on the grey line = perfect).
- `station_timeline.png`: one station's real level with the 1 h and 3 h forecasts drawn at the hour they were for.

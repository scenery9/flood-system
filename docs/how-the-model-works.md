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
| Tide / daily cycle | What the river did in the 3 hours after the same moment 12 h ago (about one tide) and 25 h ago (about one lunar day). The 3-hour flood chance only uses these at tidal rivers (tide strength 0.3 or more, see below) |
| Rain | Rain totals over the last 1, 3, 6, 24 and 72 h |
| Rain history | Wet hours in the last 24 h, current run of rainy hours, wet days in the last 3, and **API** |
| Upstream | Average level change and rain at the stations upstream (from `stations.json`) |
| Weather forecast | Open-Meteo and MET Malaysia rain forecast for the next 1-3 days |
| Rain nearby (option, see below) | Average and heaviest rain over the last 1 and 3 h at other gauges within 15 km |
| River jumpiness (not used, see below) | How fast this river usually rises after heavy rain, and how much it usually moves in an hour |

**Rain nearby (`nearby_rain()` in `features.py`, added 14 Dec 2026).** A storm often hits gauges around
a river before it reaches the river's own gauge. For the three floods the model missed, nearby gauges
logged heavy rain 1 to 5 hours early. So each station gets the average 3-hour rain, the heaviest 1-hour
rain and the heaviest 3-hour rain at other gauges within 15 km (straight-line distance). Stations with
no gauge that close get empty values. Like every input, it only uses hours up to now, and it can only
raise a flood chance. It is offered as an input option ("measured + rain nearby"), but it is not part of
the default inputs, because it did not catch more floods yet. There are still too few logged floods for
the model to learn what heavy nearby rain means. Full result in `development-log.md` ("Rain nearby tried").

**River jumpiness (`jumpiness()` in `features.py`, added 14 Dec 2026).** Two facts that describe each
river, worked out from its own JPS logs. Both are shares of the gap from Normal to Danger, so rivers
that measure from different zero points can be compared.

- **Rain response:** the middle value (median) of how far the river rose in the 3 hours after a
  heavy-rain hour (at least 10 mm in the last 3 hours). 0.2 means it usually climbs a fifth of the
  way to Danger. It stays empty until the river has seen at least 6 heavy-rain hours (about two storms).
- **Flashiness:** the average size of an hourly change. It is the Richards-Baker flashiness index
  (Baker et al., 2004) adapted from daily water flow to hourly water level. Rivers near the sea move
  with the tide, so this one can look high there even without rain, which is why rain response is the
  main fact. It stays empty for the first 72 hours.

Each value at hour *t* uses only readings up to *t*, so it never peeks at the future, and it settles as
more storms are logged. **Taken out of the input choices on 14 Dec 2026** because it cut the real-flood
test from 2 floods caught to 1. Full result in `development-log.md` ("River jumpiness tried and taken
out"). The code stays for a retest after the monsoon. The districts with the most flood hotspots in the news (Klang, Petaling, Hulu Langat,
Melaka Tengah, Alor Gajah, Jasin) are scored separately in `metrics.json` under `by_district`, only to
check the results. News is never a model input.

The MET Malaysia rain radar and 3-hour nowcast on the app's Weather page are **not** model inputs. They are pictures
for people to look at, with no data the model can read.

**Tide strength (`tide_strength()` in `features.py`, added 15 Dec 2026).** How well a 12.42-hour and a
23.93-hour wave fit the river's level over the last 14 days, from 0 (no tide) to 1 (pure tide), updated
once a day. Tide gates near Kuala Selangor and Klang score 0.8 or more, and the rain-fed flood rivers
score under 0.1. It is not a model input (that was tried and hurt the storm floods). It only decides
which rivers keep the tide inputs in the 3-hour flood chance (`gate_cycle()` in `probability.py`).

**Storm rise (`storm_rise()`, added 19 Dec 2026, switched off).** The typical rise from just before heavy
rain to the peak at each river. It caught fewer real floods (3 of 5 fell to 1 of 5), so
`USE_STORM_RISE = False`.

**API (antecedent precipitation index):** rain over the last 7 days, where each older day counts
0.85 times as much as the day after it. It measures how soaked the ground already is: wet ground
sends more rain into the river.

## 3. What the model predicts (the "targets")

| Forecast | Target | Shown as |
|---|---|---|
| Next hour (t+1) | Level at *t+1* minus level at *t* | `next_1h` in `forecast.json` |
| Next 3 hours (t+3) | Level at *t+3* minus level at *t* | the main forecast in the app |
| 3 h flood chance (**main alert**) | Does the level reach Alert / Warning / Danger in the next 3 h? Headline: **Danger**, alert at 50% | `flood_chance_3h` (%) |
| 24 h flood chance (hidden in the app for now) | Does the highest level in the next 24 h reach Alert / Warning / Danger? | `flood_chance` (%) |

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
- **Flood chance**, **calibrated**: a stated 40% should happen about 40% of the time. Calibration
  (Platt scaling) is fitted on the newest days that together hold at least 20 crossings, up to 7 days,
  so one quiet day cannot push every chance down. The **3-hour
  chance of reaching Danger** is the main alert (alert at 50%); its Warning % and the 24-hour chance
  are not shown in the app, because they missed every real flash flood tested (section 7b).
- **Known problem with one reason (found 29 Dec 2026, not fixed yet).** The app can say that 3-day rain "lowers the
  chance". The rain does not do this. The 3-day total was missing in about 69% of the training rows, and the model
  gives those rows a slightly higher chance, so almost any recorded total gets a small negative share, even 0 mm.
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
"chance of flood near (river)" and explains that a flood means the river reaching Danger. It does not
mean "your street floods" (that needs flood maps).

## 7b. Flood warning test on real floods (`replay.py`, `warnscore.py`)

Each real flood week is held out of training at every station; the frozen model then runs hour by
hour through it. A flood event is the first hour at a JPS level after at least 6 hours below it.
A warning is the 3-hour chance of that level at 50% or more while the river is still below it.
Hit = a warning 1-3 hours before the event; miss = none; false alarm = a warning not followed by
the level within 3 hours. Scores: detection rate (POD), false alarm rate (FAR), CSI, lead time and
Brier skill, compared with a simple rule (warn when the river is already one JPS level below).

Result (8 Dec 2026, 4 floods: Dengkil, Jenderam Hilir, Batu 9 and Pekan Meru, 24 Nov - 1 Dec 2026,
with the weather forecast): Danger POD 50%, FAR 33%, CSI 0.40 (simple rule 0.25), Brier skill
+0.17, warned 1-3 h ahead. Warning: POD 0%, Brier skill -0.03; the river was flat, then passed
Warning in the same hour as a 35-50 mm downpour, so nothing in the inputs showed it coming. More
warning time needs radar rain nowcasts (FYP2). Four floods is a small test.

Latest result (20 Dec 2026, data to 18 Dec, 5 floods with Taman Desa Kemuning in Klang added): Danger
3 of 5 caught (Dengkil 74%, Pekan Meru 75%, Kemuning 93%), no false alarms, CSI 0.60 (simple rule
0.375), Brier skill +0.18, warned 1-3 h ahead. Still missed: Jenderam Hilir (rose from halfway to
Danger in one hour) and Batu 9 (no rain at its gauge until it flooded). The steps that got here are in
`development-log.md`.

## 7c. 15-minute flash flood check (`flash.py`, tested 21 Dec 2026, not used)

A separate check on the 15-minute readings, next to the hourly model, aimed at the two floods it misses.
Three rules were tested, each with cut-offs chosen on days outside the 5 test floods and then frozen.
- **Fast rise:** the river rose 10% of its Normal-to-Danger gap in about 30 minutes, with 20 mm or more of
  rain in the last hour here or within 15 km, while at least halfway to Alert.
- **Heavy rain nearby (Watch):** 50 mm or more in the last hour at a gauge within 15 km.
- **Long steady rain:** rain kept going for 2 to 6 hours and dropped 20 to 80 mm, while the river was
  rising. No setting caught any Danger crossing.

A catch here needs a flag 15 minutes to 3 hours before Danger, because flash floods give little time.

| Rule | False share of alerts, other days | Test floods caught |
|---|---|---|
| Fast rise | 0.92 | Kemuning only (already caught by the hourly model) |
| Watch | 0.99 | Jenderam Hilir, 131 min ahead |
| Long steady rain | no alerts that reached Danger | none |

It failed both pass marks set before the run: the hourly model plus the check still catches 3 of 5, and
the fast rise false share is far above 0.5. Only 18 of 133 Danger crossings on the other days followed
heavy rain (the rest were tides), and every flood followed a short storm, with the longest rain spell
before any flood at 2.5 h. Batu 9 had under 12 mm at gauges within 15 km. The code and tests stay as an
experiment for when more storm floods are logged.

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

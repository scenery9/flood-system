# How sure is the forecast? Range hit rate and flood chance

This note explains how the app tells people how sure the AI forecast is. It covers why we
changed it, the method, what was built, the test results and the limits.

## 1. The question

The idea was to show lines such as "90% confidence that the river reaches X m (Warning) in
1 hour" or "60% confidence that the flood will happen in 3 hours". Those two examples are
two different kinds of number, so we handle them in two different ways.

| Example | What it really is | How the app shows it |
|---|---|---|
| "60% chance of a flood in 3 hours" | The chance that a yes/no event happens | The 3-hour flood chance. This was already built, so nothing changed. |
| "The river will be about X m in 1 hour" | A range for a number, with a stated hit rate | The likely range now says how often it was right, for example "Right about 8 in 10 times". |

We avoid the word "confidence" in the app. A 90% range does not mean the model is 90% sure.
It means that on past hours we never trained on, the real level fell inside the range 9 times
in 10. People read this kind of frequency wording ("8 in 10 times") more correctly than
percentages (Gigerenzer & Hoffrage 1995, doi:10.1037/0033-295X.102.4.684).

## 2. The 3-hour flood chance (already built)

`ml/flood_ml/probability.py` trains one XGBoost classifier per JPS level. Each one answers
"Will the river reach this level within 3 hours?" (and within 24 hours). Platt scaling then
turns the raw score into an honest chance. Platt scaling is a small formula,
`p = 1 / (1 + exp(-(a*z + b)))`, fitted so that a stated 30% happens about 3 times in 10.

What changed: the calibration record in `metrics.json` and `forecast.json` now also holds a
**reliability table**. For each band of stated chance (0-10%, 10-30%, 30-60%, 60-100%) it lists
the stated average and how often the river really reached the level. This lets the report
show whether "60%" really meant about 6 in 10. The table is built on the same day Platt
scaling was fitted on, so it is a little kinder than a fully unseen day. A `reliable` flag
(at least 20 river crossings on that day) already tells the app when the chance is too thin
to trust.

### Fix: the chance formula ran off to infinity (14 Dec 2026)

The new reliability table exposed a bug. On the practice data, the 3-hour Alert chance said
100% for all 55 hours of its calibration day, but the river reached Alert in only 6 of them
(11%).

**Cause.** On that day the model had already separated the 6 flood hours from the rest
perfectly (flood hours scored about +0.3, the rest about -8.9). The old fitting loop took full
Newton steps towards the exact targets 1 and 0. With perfectly separated data there is no
finite best answer, so the numbers ran off (a = 48,000, b = 72 million) and the sum overflowed.
The result put every hour at 100%.

**Fix** (`platt()` in `ml/flood_ml/probability.py`), using the two standard remedies for this
exact problem.

1. **Platt's smoothed targets** (Platt 1999). Flood hours aim at (N+ + 1)/(N+ + 2) and other
   hours at 1/(N- + 2), instead of exactly 1 and 0. A perfect split then still has a finite
   best answer.
2. **Safe steps** (Lin, Lin & Weng 2007, doi:10.1007/s10994-007-5018-6). Each Newton step is
   halved until it really lowers the error, and the error is computed in a form that cannot
   overflow.

**After the fix**, the same day gives a = 0.61 and b = 1.74. The average stated chance is 11.3%
against 10.9% that really happened, and hours stated at about 89% did flood. That day still
had only 6 floods, so the existing `reliable` flag (at least 20) marks it as too thin to trust.
A new test (`test_platt_stays_finite_when_floods_are_perfectly_separated`) keeps this from
coming back.

## 3. The level range (new)

### The old way and its problems

The range used to be `prediction ± band_m`, where `band_m` was the error size the model
stayed under 8 times in 10. This had three problems.

1. **One width for everything.** It was the same for every station and every weather state.
   Errors are bigger while a river is rising towards a flood, so the range missed more often
   exactly when it mattered most.
2. **Measured on the test set.** The width came from the same rows used to judge the model,
   so it could not be checked fairly.
3. **Never checked.** Nothing measured how often the real level fell inside the range.

### The new way: split conformal prediction

Conformal prediction sets the range width from errors on data the model did not train on.
The resulting range holds the real level at the stated rate on new data, as long as the new
data behaves like the held-out data (Angelopoulos & Bates 2023, doi:10.1561/2200000101).
It needs no extra library, only numpy.

The steps (`ml/flood_ml/conformal.py`, `range_band()` in `ml/flood_ml/train.py`):

1. **Held-out errors.** The pipeline already checks the chosen inputs on the newest 3
   training days, each predicted by a model fitted only on earlier days (rolling origin).
   We reuse those days and record how far each prediction was from the real level.
2. **Two groups by water state.** Each row is "high water" when the river is at least half
   way from Normal to Alert at forecast time, otherwise "normal". This uses only what is
   known when the forecast is made. Keeping the groups apart is called Mondrian conformal
   prediction (Vovk, Gammerman & Shafer 2005, doi:10.1007/b106715). It gives a wider range
   during high water.
3. **The width.** For each group, sort the errors and take the one at position
   `ceil((n + 1) × 0.8)`. This small "+1" makes the 80% hold even with few rows. A group with
   fewer than 30 rows borrows the wider of its own and the overall width.
4. **The check.** The test set (the newest 20% of data, never used for the width) then
   measures the real hit rate, overall and on high-water hours.
5. **The claim gate.** The forecast file carries `range_coverage: 0.8` only when the test
   hit rate is at least 75% overall and at least 75% on high-water hours (when there are at
   least 30 such hours). Otherwise the app still shows the range but does not say
   "8 in 10".

The same is done for the 1-hour forecast.

### Other recent methods we did not use (yet)

Rivers change behaviour over time, so a fixed width can drift. Adaptive conformal methods
nudge the width after every new reading to keep the hit rate on target, for example
Conformal PID control (Angelopoulos, Candès & Tibshirani 2023, NeurIPS 2023) and EnbPI
(Xu & Xie 2023, doi:10.1109/TPAMI.2023.3272339). They need the forecast to run in a
continuous loop with feedback, which our hourly GitHub Actions job does not keep yet. They
are a sensible next step.

## 4. What the app shows

Reading order on the "Why does the AI say this?" screen: the level first, then the range,
then how sure.

- **Gauge:** "Now → By 1:30 PM" boxes stay the largest text. Under them, the "Likely range"
  box shows the range in bold and a small grey line "Right about 8 in 10 times". The
  "In 1 hour" box shows its level, then its own range and its own hit rate as small grey lines.
  Each hit rate appears only when the test check confirmed that forecast's range.
- **Detail rows:** "Likely range" has the same small grey line under its label.
- **Read aloud** says each range right after its own level, then how often it was right, for
  example "In one hour, about 19.99 metres, likely between 19.93 metres and 20.05 metres.
  Right about 8 in 10 times." Screen readers read the same boxes.
- All text is in English, Malay and Chinese.
- When `range_coverage` is missing or not a real share (0 to 1), the extra line is hidden.

## 5. Files changed

| Part | File | Change |
|---|---|---|
| ML | `ml/flood_ml/conformal.py` | New: width, groups, check, claim gate |
| ML | `ml/flood_ml/train.py` | `range_band()` from validation days |
| ML | `ml/flood_ml/run.py` | Builds and checks the 3 h and 1 h ranges, prints the hit rate |
| ML | `ml/flood_ml/predict.py` | Width by water state, writes `range_coverage` |
| ML | `ml/flood_ml/probability.py` | Reliability table in the calibration record |
| Core | `packages/flood_core/.../forecast.dart`, `forecast_service.dart` | Reads `range_coverage` |
| App | `river_gauge.dart`, `forecast_why_screen.dart`, `forecast_text.dart` | Hit-rate line |
| Tests | `ml/tests/test_conformal.py`, `forecast_test.dart`, `large_text_test.dart` | New checks |

## 6. Results

Tests: ML 134 passed, core package 509 passed, app 163 passed (1 skipped as before),
analyzer clean.

Practice-data run (`python -m flood_ml.run --practice --now 2026-11-17T03:00:00Z`). This is
generated data, **not a real result**. It only shows that the pipeline works end to end.

| Forecast | Range normal | Range high water | Test hit rate overall | Test hit rate, high water | Stated in app? |
|---|---|---|---|---|---|
| 3 hours | ±0.024 m | ±0.082 m | 76% (4,032 hours) | 73% (974 hours) | No |
| 1 hour | ±0.019 m | ±0.042 m | 78% (4,032 hours) | 75% (942 hours) | No |

What this shows:

- The high-water range is about 3 times wider than the normal range for 3 hours, so the
  range now widens when the river is high, as intended.
- The hit rates landed a little under the 80% target. The 3-hour high-water rate (73%) fell
  below the 75% floor, so the gate held back the "8 in 10" line. The app still shows the range.
  This is the gate doing its job: the app does not claim a rate the test did not confirm.
- The width comes from only 378 held-out hours (97 in high water), so it is a little narrow.
  More real data, or more validation days, should bring the rate closer to 80%.
- The old single width was ±0.035 m (3 hours). It was measured on the test set itself, so it
  looked right on that set by design but was never a fair check.

The real-data result will be added after the next run on logged JPS readings.

## 7. Limits

- The hit rate holds on average over many hours, not for each single forecast.
- The held-out days and the test days are close in time. A season unlike them (for example
  the first big monsoon after a dry spell) can lower the real hit rate until the model is
  retrained.
- Real floods are rare in the data, so the high-water width rests on fewer rows. The claim
  gate hides the "8 in 10" line when the high-water check fails.
- The 24-hour AI chance stays hidden in the app, because it missed the real flash floods it
  was tested on. The 24-hour chance from past readings is now hidden too (see section 8).
  The 3-hour Danger chance is the only chance shown.

## 8. 24-hour chance hidden in the app (14 Dec 2026)

- The "Next 24 hours" tab on the "Why" screen is gone. The screen now shows one view: the
  3-hour forecast, the 3-hour flood chance, then the 3-hour chance for the area in full
  (which river, where the number comes from, a riskier river nearby), then the rain outlook.
- Home and the station page no longer fall back to the 24-hour chance from past readings.
  They show the 3-hour AI chance only.
- A river that is at Danger now is still always shown, even when there is no AI chance.
- To bring the 24-hour view back, set `AppController.show24hChance = true`. The past-readings
  table and its code are kept.

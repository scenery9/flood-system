# Case 2. More flood samples in training (augmentation)

Run in Dec 2026 with `readings_dec.csv` and the weather forecast files.

## Question

The supervisor asked whether adding more flood samples to the training data, for example 80% flood and 20% normal, helps the model find floods. Two ways were tested. The first changes the share of real rows (the balance test). The second adds made-up flood storms (mock storms).

## How it was tested

- Only the training data changes. Every version is calibrated on the same real calibration days and scored on the same real test set, which is the newest 20% of hours from 3 Dec 18:00 onwards.
- Mock storms and rebalanced rows were never scored, so the results show whether they help on real floods.
- Mixes that drop rows at random were trained 5 times with a different random pick, and the tables show the average.
- A row counts as an alarm when the model's flood chance is 50% or more.
- Real data was not changed. The checksums of the reading files and `metrics.json` are the same before and after, and all 161 ML tests pass.

### Training mixes

| Mix | What it holds |
|---|---|
| Real only (as today) | All real training rows |
| Real + scaled storms | Real rows plus 3 real storms scaled up to flood size |
| 50/50 | All real floods, with normal rows dropped until floods make up 50% |
| 80/20 | All real floods, with normal rows dropped until floods make up 80% |
| Real + mock storms | All real rows plus 1,221 mock flood storms |
| 80/20 with mock storms | Real floods and mock storms, with normal rows dropped until floods make up 80% |

### How the mock storms were made

- Each storm is medium rain (2.5 to 10 mm per hour) or heavy rain (above 10 mm per hour) lasting 3, 6 or 12 hours. A smaller group of fast floods uses 1 hour of very heavy rain.
- After the rain, the river rises to just above Danger and then drains away.
- The delay and drain speed for each station come from a simple rain-to-river model fitted on that station's own real storms. This is the linear reservoir, a basic hydrology model in which rain fills the river like a bucket and the extra water drains at a steady rate (Nash 1957).
- 35 stations had enough real storms to fit. Each one got 10 virtual copies so the storms would not overwrite real readings.
- The storm mix is 223 slow heavy 3 h, 182 slow heavy 6 h, 172 slow heavy 12 h, 215 slow medium 3 h, 207 slow medium 6 h, 200 slow medium 12 h, and 22 fast 1 h storms.
- With realistic physics, the rivers almost never reached Danger. Most would need about 690 mm of rain, while the heaviest real storm in the data was 162 mm. So the river rise was drawn directly up to Danger, and the size of the rise follows our rule instead of real physics.
- Mock rows start at the first rain, and the calm hours before each storm are left out. This matters because an earlier version marked dry hours before a storm as "flood coming", and that made the 24 h model no better than guessing.

## Results

Scores are explained in [case1-balanced-test-set.md](case1-balanced-test-set.md). **Brier skill** shows how realistic the chances are. Above 0 means better than always guessing the usual flood rate.

24 h Warning (312 flood rows in the real test set):

| Training mix | Training rows | Flood share | PR-AUC | Precision | Recall | F1 | Caught | False alarms | Brier skill |
|---|---|---|---|---|---|---|---|---|---|
| **Real only (as today)** | 35,939 | 8% | **0.592** | **0.85** | **0.28** | **0.42** | **86** | 15 | **0.39** |
| Real + scaled storms | 35,928 | 8% | 0.587 | 0.80 | 0.26 | 0.39 | 80 | 20 | 0.39 |
| 50/50 | 5,714 | 50% | 0.520 | 0.74 | 0.23 | 0.35 | 72 | 26 | 0.34 |
| 80/20 | 3,571 | 80% | 0.434 | 0.68 | 0.16 | 0.26 | 51 | 24 | 0.28 |
| Real + mock storms | 52,304 | 17% | 0.262 | 0 | 0 | 0 | 0 | 0 | 0.14 |
| 80/20 with mock storms | 11,276 | 80% | 0.249 | 0 | 0 | 0 | 0 | 0 | 0.14 |

3 h Danger (33 flood rows in the real test set):

| Training mix | Training rows | Flood share | PR-AUC | Precision | Recall | F1 | Caught | False alarms | Brier skill |
|---|---|---|---|---|---|---|---|---|---|
| **Real only (as today)** | 35,360 | 1% | 0.850 | 0.94 | **0.48** | **0.64** | **16** | 1 | **0.58** |
| Real + scaled storms | 35,353 | 1% | 0.857 | 1.00 | 0.42 | 0.60 | 14 | 0 | 0.58 |
| 50/50 | 564 | 50% | 0.684 | 0.20 | 0.01 | 0.01 | 0 | 0 | 0.30 |
| 80/20 | 352 | 80% | 0.413 | 0 | 0 | 0 | 0 | 0 | 0.13 |
| Real + mock storms | 55,560 | 6% | 0.332 | 0 | 0 | 0 | 0 | 0 | 0.17 |
| 80/20 with mock storms | 3,846 | 80% | 0.234 | 0 | 0 | 0 | 0 | 0 | 0.11 |

## Findings

1. **No mix beat today's model.** The real-only model caught the most floods in both tables. Real + scaled storms had a slightly higher 3 h Danger PR-AUC (0.857 against 0.850), but it caught 2 fewer floods.
2. **The 50/50 and 80/20 mixes threw away too much data.** To reach 80% floods, about 90% to 99% of normal rows had to go. The 3 h Danger 80/20 model kept only 352 rows, which is too few to learn from, so it never gave a chance above 50%.
3. **Rebalancing made the raw chances far too high.** Before Platt scaling, which is the step that turns raw scores into realistic chances, the 80/20 model's Brier score was about 0.28, against 0.02 for today's model. Van den Goorbergh et al. (2022) warn about this risk.
4. **Only 3 real storms could be scaled up**, so that mix barely differed from today's model.
5. **Mock storms taught the model the wrong pattern.** Real floods in this data mostly come with little recent rain (about 2.5 mm) and a river that is already high or falling slowly. Mock floods all come with heavy rain (about 25.6 mm) and a fast rise. The model learned that heavy rain means a flood, and because real floods do not look like that, it missed all of them.
6. **The test period holds only 4 rain-driven flood rows**, so this data cannot show whether mock storms would help with rain floods.

## Conclusion

Augmentation was tested in two ways and rejected, because both lowered every score on real data. The real problem is too few real floods, and made-up samples do not fix it because they do not match how floods happen at these stations. Today's real-only model stays in the app.

## Next step

The logger now collects river and rain readings from Kelantan, Terengganu, Pahang and Johor during the monsoon, for training only. Those real floods can be used later for transfer learning, which means training on many stations' floods and then using that knowledge for Selangor and Melaka. This is the supervisor's other suggestion. The weekly count in `python -m jps_logger.flood_count` shows when there is enough data, which is 3 flood waves and 50 Danger crossings.

## Files

- Script at [ml/flood_ml/balance_test.py](../ml/flood_ml/balance_test.py)
- Mock storm maker at [ml/flood_ml/mockstorm.py](../ml/flood_ml/mockstorm.py)
- Full results at `ml/output/balance_test/summary.json`, plus a sample storm picture at `ml/output/balance_test/mock_example.png`. Neither is tracked by git.
- Run again with `python -m flood_ml.balance_test --readings readings_dec.csv --weather ../data/forecast` from the `ml/` folder

## Sources

Check each DOI at doi.org before citing.

- van den Goorbergh, R. et al. (2022). The harm of class imbalance corrections for risk prediction models. *JAMIA*. doi:10.1093/jamia/ocac093
- Karimanzira, D. (2024). *Stats*. doi:10.3390/stats7030049. It adds synthetic extreme flood events to training (look up the exact title before citing).
- Hitokoto, M. & Araki, R. (2024). IAHR conference paper. doi:10.64697/HIC2024_P724. It adds virtual large floods to machine learning training (look up the exact title before citing).
- Nash, J. E. (1957). The form of the instantaneous unit hydrograph (linear reservoir, foundational)

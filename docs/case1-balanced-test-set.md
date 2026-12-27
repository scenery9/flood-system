# Case 1. Today's model scored on a balanced test set

Run on 27 Dec 2026 with `readings_dec.csv` and the weather forecast files.

## Question

The supervisor asked how the model scores when the test set holds far more floods than real life, for example 50% flood and 50% normal, or 80% flood and 20% normal.

## How it was tested

- The model is today's model, trained on real data only and calibrated on real calibration days. It is the same model as the "real only" row in Case 2.
- Only the test set changes. The real test set is the newest 20% of hours, from 3 Dec 18:00 onwards.
- To build the balanced test sets, every real flood row in the test period is kept, and normal rows are dropped at random until floods make up 50% or 80%.
- Each balanced set was built 20 times with a different random pick of normal rows. The tables show the average, and the ranges show the lowest and highest result.
- A row counts as an alarm when the model's flood chance is 50% or more, which is the cut-off the app uses.
- Real data was not changed. The checksums of the reading files and `metrics.json` are the same before and after the run.

Two models were tested.

| Model | Question it answers | Real test rows | Flood rows | Separate flood events |
|---|---|---|---|---|
| 24 h Warning | Will the river reach Warning within 24 hours? | 9,526 | 312 | 7 |
| 3 h Danger | Will the river reach Danger within 3 hours? | 11,583 | 33 | 11 |

## Scores explained

- **Accuracy** is the share of all rows the model got right.
- **Precision** is the share of alarms that were real floods.
- **Recall** is the share of real floods the model caught.
- **F1** combines precision and recall into one number.
- **PR-AUC** shows how well the model ranks flood rows above normal rows, from 0 to 1.
- **ROC-AUC** is a similar ranking score that does not depend on how many floods the test set holds.
- **Brier score** measures how far the stated chances are from what happened. Lower is better.

## Results

24 h Warning:

| Test set | Rows | Accuracy | Precision | Recall | F1 | PR-AUC | ROC-AUC | Floods caught | Missed | False alarms | Brier |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Real (as today) | 9,526 | 0.975 | 0.851 | 0.276 | 0.416 | 0.592 | 0.958 | 86 | 226 | 15 | 0.021 |
| 50/50 | 624 | 0.637 | 0.996 (0.98 to 1.00) | 0.276 | 0.432 | 0.953 (0.94 to 0.97) | 0.956 | 86 | 226 | 0.4 | 0.278 |
| 80/20 | 390 | 0.421 | 0.998 (0.99 to 1.00) | 0.276 | 0.432 | 0.986 (0.98 to 0.99) | 0.951 | 86 | 226 | 0.1 | 0.444 |

3 h Danger:

| Test set | Rows | Accuracy | Precision | Recall | F1 | PR-AUC | ROC-AUC | Floods caught | Missed | False alarms | Brier |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Real (as today) | 11,583 | 0.998 | 0.941 | 0.485 | 0.640 | 0.850 | 0.999 | 16 | 17 | 1 | 0.001 |
| 50/50 | 66 | 0.742 | 1.000 | 0.485 | 0.653 | 0.998 (0.99 to 1.00) | 0.998 | 16 | 17 | 0 | 0.175 |
| 80/20 | 41 | 0.585 | 1.000 | 0.485 | 0.653 | 0.999 (0.99 to 1.00) | 0.997 | 16 | 17 | 0 | 0.281 |

## Findings

1. **Recall did not change.** The model caught 86 of 312 Warning floods and 16 of 33 Danger floods in every test set. Recall only counts real floods, so removing normal rows cannot change it.
2. **Precision and PR-AUC look almost perfect on the balanced sets.** This happens because most normal rows were removed, so very few false alarms are left to count. The model itself did not get better.
3. **Accuracy went down, not up.** On the real test set, accuracy is high because almost every row is normal and the model rarely raises an alarm. On the 80/20 set, most rows are floods, and the model misses about half to three quarters of them, so accuracy falls to 0.42 for Warning and 0.59 for Danger.
4. **ROC-AUC stayed the same.** It does not depend on the flood share, so it is the fairest single score to compare across test sets.
5. **The Brier score got much worse.** The model gives chances that suit real life, where floods are rare. On a test set where 80% of rows are floods, those chances look far too low.
6. **The balanced sets are small.** The 3 h Danger 80/20 set holds only 41 rows (33 floods and 8 normal), and its floods come from 11 events. One more caught or missed flood would move the scores a lot.

## Conclusion

A balanced test set makes precision and PR-AUC look much higher, while the model stays the same. It does not show how the model would behave in the real app, where floods are rare. The scores to report as the main result are the real test set scores. The balanced scores can be shown beside them to explain why accuracy alone is not a good measure for rare floods.

The main weakness that Case 1 shows is recall. The model catches only 28% of Warning floods and 49% of Danger floods. Case 2 tried to raise recall by adding more flood samples to training, and that did not work (see [case2-augmentation.md](case2-augmentation.md)).

## Files

- Script at [ml/flood_ml/balanced_test_set.py](../ml/flood_ml/balanced_test_set.py)
- Full results at `ml/output/balance_test/case1_summary.json`, which is not tracked by git
- Run again with `python -m flood_ml.balanced_test_set --readings readings_dec.csv --weather ../data/forecast` from the `ml/` folder

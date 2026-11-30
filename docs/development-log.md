# Development log (rounds 1 to 10)

The round-by-round build notes, setup history and test-plan tables that used to be the
README. Kept unchanged for reference. The current overview is in the main `README.md`.

## Rounds 1 to 3: backend core

`packages/flood_core` is the app's logic layer in pure Dart: data models, risk rules and
the services behind Home, Station Detail, Manage My Areas, Live Rainfall, Live River
Level, Warnings and Share. It has no screens. The Flutter app will import it later.

**All station data here is SAMPLE data** (invented thresholds and readings). The live
feed plugs in later by writing one new class that implements `StationRepository`.

## Which function serves which screen

| Screen | Call |
|---|---|
| Home | `HomeService.load()` → area cards + high-risk list |
| Station Detail | `MonitoringService.statusFor(id)` |
| Manage My Areas / star button | `FollowedAreasService` (`follow`, `unfollow`, `toggle`, max 5) |
| Live Rainfall / River Level | `StationListService.apply(...)` (search, state filter, sort) |
| Warnings | `WarningService.active(...)` |
| Share button | `ShareFormatter.statusText(...)` |

## Rules built in (change in one place if your supervisor disagrees)

- Risk level comes from river level vs the station's thresholds (`risk_calculator.dart`).
- Percent = rise from normal level towards the next level, 0–100.
- A reading older than 3 hours is stale: still shown, never raises a warning.
- Sensor codes -9999 / -8888 count as "no data".
- Rainfall bands 10 / 30 / 60 mm/hr are provisional (`risk_level.dart`).

## Run the tests

**On GitHub (no install):** push this folder to a GitHub repo. The "Tests" workflow runs
on every push; see the Actions tab for a green tick or red cross.

    git init
    git add .
    git commit -m "Backend core round 1"
    git branch -M main
    git remote add origin https://github.com/<your-username>/<your-repo>.git
    git push -u origin main

**On your computer (after installing Flutter, which includes Dart):**

1. Install Flutter by following https://docs.flutter.dev/get-started (choose Windows → Android).
   Install to a short path with no spaces, e.g. `C:\dev\flutter`.
2. Keep this project outside OneDrive, e.g. `C:\dev\fyp-flood-system`.
3. Run `flutter doctor` and fix anything marked with a red cross.
4. Then:

       cd C:\dev\fyp-flood-system\packages\flood_core
       dart pub get
       dart test

Expected last line: `All tests passed!` (316 tests).

## Test plans

| Plan | File | What it checks |
|---|---|---|
| TP1 Models | models_test | level order, threshold validation, fault-code cleaning, rain bands |
| TP2 Distance | models_test | zero, known distance, symmetry, invalid coordinates |
| TP3 Risk level | risk_calculator_test | every threshold boundary, percent, 0–100 clamp |
| TP4 Missing/old data | risk_calculator_test | no reading, offline sensor, rainfall-only, stale boundary, clock skew |
| TP5 Cause + distance | risk_calculator_test | cause wording, distance needs both locations |
| TP6 Followed areas | followed_areas_test | add, duplicate, limit of 5, unknown id, unfollow, toggle, restart, damaged data, failure |
| TP7 Search/filter | station_list_test | case, district/state match, no match, state filter |
| TP8 Sorting | station_list_test | risk, percent tie, nearest, no location, rainfall mode, list not mutated |
| TP9 Monitoring/detail | home_warning_share_test | all stations, one station, unknown id, source failure, empty |
| TP10 Home | home_warning_share_test | cards order, high-risk rules, limit, removed station |
| TP11 Warnings | home_warning_share_test | order, minimum level, newest first, none |
| TP12 Share | home_warning_share_test | full, stale and no-data text |
| TP13 Sample data | regression_test | ids unique, every UI case present |
| TP14 Regression | regression_test | whole flows: one function must not change another's result |

## Round 2: public actions, staff portal, assistant

| Screen | Call |
|---|---|
| Evacuation | `EvacuationService.nearest(...)`, `directionsUrl(...)` |
| Headcount | `HeadcountService.submit(...)`, staff `summary(...)` |
| Report Flood Damage / My reports | `DamageReportService.submit(...)`, `mine(...)` |
| What To Do | `GuidanceService.steps(...)`, `forStatus(...)` |
| My Alerts | `AlertService` (`setRiskRule`, `setWaterLevelRule`, `evaluate`) |
| Settings | `SettingsService` + `AppSettings` |
| Ask the Assistant | `AssistantService.ask(...)` (rule-based, free, lists its sources) |
| Staff login | Supabase Auth, then `StaffAccountService.sessionFor(userId)` |
| Staff Accounts | `StaffAccountService` (Super Admin only) |
| Damage Reports (staff) | `DamageReportService.list / verify / reject / markDuplicate` |
| Resource / Evacuation Points | `ResourceService`, `EvacuationService` staff methods |
| Map Inventory, Supply Alerts | `ResourceService.mapItem`, `supplyAlerts`, `expiringItems` |
| Staff Overview | `StaffOverviewService.load(...)` |

Every staff method takes the staff session first and checks the role in `AccessControl`.
Storage sits behind `Table<T>`; tests use `MemoryTable`. The Supabase connection code
(one `Table` per database table) is not written yet.

### Rules built in (confirm with your supervisor)

- Roles: Super Admin does everything; Coordinator everything except staff accounts;
  Field Officer updates stock quantity and shelter occupancy only (and only sees damage
  reports). Since Round 6 each role is limited to an area: see "Round 6" below.
- Damage reports: date not in the future and not over a year old, depth 0-10 m or blank,
  at most 5 unreviewed reports per person, reject needs a note, reviewed once only.
- Headcount: 1-30 people, one entry per household (resubmitting replaces it).
- Supply alert: stock lasts under 3 days for the people in the open centres a resource
  point supplies. Expired and unmapped stock is not counted.
- Alerts notify once when a rule becomes true, and again only after it has cleared.
- What To Do wording is a draft (English and Malay; Chinese not written).

### Database: `supabase/schema.sql`

Tables, row level security and triggers that enforce the same rules on the server, so a
modified app cannot bypass them. Paste it into the Supabase SQL Editor on a new project.
Public users need Supabase "anonymous sign-ins" turned on (Authentication settings).

`supabase/test/rls_test.mjs` runs 64 access checks (SQL1-SQL8) against a local Postgres
with a stand-in for Supabase Auth: `cd supabase/test`, `npm install`, `npm test` (needs
Node.js). It has NOT been run on a real Supabase project.

### Round 2 test plans

| Plan | File | What it checks |
|---|---|---|
| TP15 Roles | access_staff_test | permission matrix, no session, wrong role, deactivated |
| TP16 Staff accounts | access_staff_test | login, create, validation, duplicates, last Super Admin |
| TP17-18 Evacuation | evacuation_headcount_test | nearest, closed/full, directions link, staff add/delete/occupancy |
| TP19 Headcount | evacuation_headcount_test | validation, boundaries, replace, summary, withdraw |
| TP20 Report damage | damage_report_test | date/depth/description limits, anti-spam, my reports |
| TP21 Review | damage_report_test | verify, reject note, duplicate, review once, tabs, storage failure |
| TP22 What To Do | personalise_test | all levels, languages, unknown/old data |
| TP23 Settings | personalise_test | defaults, restart, damaged values, threshold |
| TP24 My Alerts | personalise_test | rules, fire once, re-arm, threshold, old data, limit |
| TP25-27 Resources | resources_overview_test | points, stock, mapping, expiry, supply alerts |
| TP28 Overview | resources_overview_test | counts, nearby risk |
| TP29 Assistant | assistant_test | every intent, Malay keywords, old data, nonsense input |
| TP30 Regression | regression2_test | public+staff flows, every staff call refuses no-session, round 1 unchanged |
| SQL1-SQL8 | supabase/test/rls_test.mjs | database access rules per role |

## Round 3: routing, map data, AI forecast

| Screen | Call |
|---|---|
| Evacuation (turn-by-turn) | `EvacuationRouteService.toNearest(user)` → live route, saved route, or none |
| Live Map | `MapService.liveMap(...)` → markers, styles, area to show |
| Operations Map (staff) | `MapService.operationsMap(session)` |
| Forecast line and "Kenapa?" | `ForecastService.load(statuses)` → summary + up to 3 reasons |

These give the screens their data. The map and route drawing are UI work (not written).

### Routing: openrouteservice

Since Round 6 the app asks our own Edge Function for routes (`EdgeRouteProvider`), so the
openrouteservice key is never inside the app. Setup is in "Round 6" below.

Rules: nearest centre is by straight line; the last route is saved and reused offline only
for the same centre and if you are within 1 km of where it started; otherwise the screen
gets a Google Maps link.

### AI forecast: `ml/` (Python)

Predicts the river level 3 hours ahead per station with XGBoost, then explains each
forecast with SHAP values (how many metres each input added or removed). The app turns
the level into Normal / Waspada / Amaran / Bahaya with the station thresholds.

**It currently runs on generated PRACTICE data. The numbers it prints are not results
and must not go in the report as findings.**

    cd ml
    python -m venv .venv
    .venv\Scripts\activate
    pip install -r requirements.txt
    python -m pytest -q
    python -m flood_ml.run --practice

Outputs in `ml/output/`: `model.json`, `metrics.json`, `forecast.json`. With real data:
`python -m flood_ml.run --readings readings.csv` (columns `station_id,time,rainfall_mm,
river_level_m`; `ml/stations.json` holds each station's thresholds and must use real values).

Station files:
- `ml/stations.json`: the app's sample stations, for practice runs and tests. Its upstream link
  (JHR-BULOH upstream of JHR-AWAT) exists only to exercise the code.
- `ml/stations_klang.json`: the Klang river target. Codes and thresholds were read from the JPS
  Selangor API on 17 Nov 2026. Taman Sri Muda (BKLG0002L) is forecast using Puchong Drop
  (BPTL0004L) and USJ 1 (BPTL0061L) as upstream stations. **Check on a map that both really
  are upstream on Sg. Klang before relying on this.** Run it with
  `python -m flood_ml.run --stations stations_klang.json --readings readings.csv`
  (`station_id` = JPS `stationCode`).
- `ml/stations_training.json` (25 Nov 2026; Melaka added 26 Nov): the training set. It keeps
  the three Klang stations unchanged and adds every other sound river station in Selangor
  (about 120) and Melaka (about 20), so the one model learns from about 140 stations
  instead of 3, and every station gets a forecast.
  - Melaka thresholds come from the Melaka site and publicinfobanjir, read with the logger's
    own code, so station codes match the stored readings.
  - `metrics.json` has `by_state`.
  - First run: Selangor MAE 0.122 m (no change 0.248 m), F1 0.76 on 52 Alert hours; Melaka
    MAE 0.185 m (no change 0.301 m), F1 0.56 on 13 Alert hours.
  - A Melaka-only model was no better on Melaka (MAE 0.184 m).
  - Made by `python -m jps_logger.stations_file` from the JPS feed and the archive.
  - Stations are left out for missing, 0 or out-of-order thresholds, under 300 readings,
    a stuck sensor, or a usual level already at or above Alert.
  - Taman Sri Muda is still the station the app shows.
  - Why: on 20–23 Nov the three Klang stations gave about 64 usable rows a day and no hour at
    Alert, so recall, F1 and AUC could not be worked out. The Selangor set gave about 2,500
    test rows with 52 Alert-or-above hours from the same days.
  - Taman Sri Muda's level follows the tide: a cycle of about 12 hours and a median daily
    swing of 1.6 m.
- Tide inputs (25 Nov 2026): `same_time_12h_ago` and `same_time_25h_ago` (see README) were
  tested against clock-based tide waves on the same rows and split.

  | Inputs | MAE | Recall | F1 | AUC | Taman Sri Muda MAE |
  |---|---|---|---|---|---|
  | The 11 inputs | 0.209 m | 0.29 | 0.36 | 0.85 | 0.345 m |
  | + the two "same time" inputs | 0.124 m | 0.65 | 0.76 | 0.94 | 0.111 m |
  | + clock waves | 0.192 m | 0.29 | 0.40 | 0.87 | 0.268 m |
  | + both | 0.122 m | 0.65 | 0.76 | 0.94 | 0.096 m |

  The two "same time" inputs alone were kept: simpler, no tide table, and easy to explain.
  The app words them as, for example, "12 hours ago, the river rose 0.42 m over the next
  3 hours", in all three languages.

Each station may list `"upstream": [ids]`; every id must be in the same file.

Method choices to confirm with your supervisor:
- Target is the change in level over the next 3 hours (added to the current level).
- Inputs: level above normal, change over 1 h and 3 h, rain over 1, 3, 6 and 24 h; and,
  averaged over the upstream stations, their level change over 1 h and 3 h and rain over 3 h
  and 6 h (left empty for a station with no upstream stations).
- Split by time (oldest 80% trains, newest 20% tests), with a 3-hour gap. No random split.
- Compared against two baselines: "no change", and the straight-line trend of the existing
  FloodWatch app (a line through the last 4 hourly levels extended 3 hours; changes slower
  than 0.02 m/h count as no change; with fewer than 4 readings it is scored as no change and
  counted in `fallback_rows`). That app fits 15-minute readings over 3 to 6 hours, so this is
  an hourly approximation of its method. Reports MAE, RMSE, and recall, precision, missed
  events and false alarms for Alert-or-above, for the model and both baselines.
- The likely range is plus or minus the error that 80% of test forecasts stayed within.

The app refuses a forecast that is over 2 hours old, dated in the future, based on old
readings, or absurd (over 5 m change), and shows nothing instead.

Not built yet: the scheduled job that runs the model hourly on the logged data and
publishes `forecast.json`; signing the file; Malay and Chinese wording for the reasons.

### Data logger: `logger/` (Python, runs on GitHub every 15 minutes)

Records every JPS Selangor river-level and rainfall station (all 9 districts, about
330 stations) into Supabase, so real readings build up for the model. JPS only shows
each station's latest value, so a reading that is not logged in time is lost.

Two GitHub workflows:
- `log_jps.yml`, every 15 minutes: stores new readings in Supabase.
- `archive_jps.yml`, daily at 03:13 Malaysia time: saves each finished day to
  `data/YYYY/MM/YYYY-MM-DD.csv.gz` in this repository and pushes it, then deletes days
  older than 30 days from Supabase (only days whose file exists), then checks the
  database size. Supabase stays around 150 MB however long the logger runs; the full
  15-minute history is in `data/` (about 0.3-0.5 MB a day, roughly 100 MB for 8 months).

Setup (once):
1. Supabase dashboard -> SQL Editor -> paste `supabase/readings.sql` -> Run.
   (If you already ran an earlier version of this file, run only the part from
   `grant select, insert, delete` to the end.)
2. Supabase -> Settings -> API Keys: note the project URL and a **secret** key
   (`sb_secret_...`). The secret key can write to the database: never put it in code,
   the app, screenshots or chat.
3. GitHub repository (must be **public** for unlimited free Actions minutes) ->
   Settings -> Secrets and variables -> Actions -> New repository secret:
   `SUPABASE_URL` and `SUPABASE_SECRET_KEY`.
4. Actions tab -> "Log JPS Selangor readings" -> Run workflow. The log should end with
   "Read N stations: ... river levels, ... rainfall readings". After that it runs by itself.
5. Nothing to set up for the archive: it uses the same two secrets. Two days after the
   first readings, the first file appears in `data/`.

Because the archive workflow pushes to the repository every day, run `git pull` before
you push your own changes.

Exporting for the model (on your computer, PowerShell):

    cd logger
    pip install -r requirements.txt
    $env:SUPABASE_URL="https://YOUR-PROJECT.supabase.co"
    $env:SUPABASE_PUBLISHABLE_KEY="sb_publishable_..."   # reading only needs this key
    git pull                                             # newest archive files
    python -m jps_logger.export --since 2026-11-18 --stations ..\ml\stations_klang.json --out ..\ml\readings.csv
    # or, without any key, from the archive files only (up to two days ago):
    python -m jps_logger.export --since 2026-11-18 --no-database --out ..\ml\readings.csv
    cd ..\ml
    python -m flood_ml.run --stations stations_klang.json --readings readings.csv

How readings are stored:
- One row per station per JPS observation time. JPS keeps showing the last value until a
  new one arrives; repeats are ignored.
- Offline (-9999), empty, future-dated and stale (over 24 hours old) readings are skipped.
  Stuck stations, such as Kg. Jawa showing an October 2025 reading, are therefore not
  stored at all; they still appear in the station list. Because nothing older than a day
  is accepted, a day is complete two days later. Since 26 Nov 2026 a day is archived the
  day after (yesterday), and the last two days are saved again on every run to add readings
  that came in late; after that the file no longer changes. The commit is named after the
  last day saved ("up to 2026-11-25"), not the day the job ran.
- Rain: JPS `hourlyRainfall` is a rolling 60-minute total, so adding up four 15-minute
  snapshots would count the same rain about four times. Both JPS totals are stored as
  given, and the export works out rain per interval from `todayRainfall` (since midnight,
  Malaysia time). After a gap over 75 minutes, or if the day total goes down, that
  interval's rain is left empty instead of guessed.
- Station names, district, river basin, position and warning levels are refreshed each run.

Limits to know:
- **Not yet tested from GitHub's servers.** The first manual run shows whether JPS answers
  requests from GitHub (some government sites block overseas servers).
- GitHub may start a scheduled run late (sometimes 15-30 minutes) when busy, and turns
  scheduled runs off after 60 days without a commit. Gaps of up to 2 hours are filled
  by the model's cleaning step; longer gaps stay missing.
- Size: Supabase keeps 30 days (about 150 MB, estimated). The daily size check warns at
  300 MB and fails at 400 MB (GitHub then emails you); lower `KEEP_DAYS` in
  `logger/jps_logger/archive.py` if that happens. Check the real size after the first
  week. At 500 MB Supabase switches to read-only and new readings would be lost.
- If the archive job fails, those days stay in Supabase and are archived on the next
  successful run; nothing is deleted without its file.
- A district that cannot be read is reported as a warning and skipped; the run fails
  only when nothing could be read.

### Data logger test plans

| Plan | File | What it checks |
|---|---|---|
| LG1 Reading the JPS feed | logger/tests/test_jps | Malaysia time to UTC, offline/empty/future/stale readings, bad values |
| LG2 Station list | logger/tests/test_jps | both feeds combined, positions, basins, warning levels |
| LG3 One logging run | logger/tests/test_collect_export | stores all three tables, failing district, nothing read, dry run, duplicates |
| LG4 Supabase connection | logger/tests/test_collect_export | key only in apikey header, chunks, errors hide the key, paging |
| LG5 Rain per interval | logger/tests/test_collect_export | day total not rolling hour, midnight, gaps, corrections, per station |
| LG6 Export | logger/tests/test_collect_export | CSV the model reads, rainfall-only stations, limit to a river |
| LG10 0.00 m glitches (logger) | logger/tests/test_zero_glitch | a 0.00 far from the previous reading (2 h or less) is skipped and reported; a 0.00 the tide passes through, negative levels and other jumps are kept; nothing recent to compare: kept; the check failing keeps the reading; no lookup when there is no 0.00 |
| TP58 SOS (moved 26 Nov 2026) | app ui_test | SOS is only in the Danger checklist on Prepare (under "Your way out"), not on Home or the other levels; tap, hold for 2 s, early release, SMS with location and "phone app cannot open" still work there |
| LG11 Why a reading is unusable | logger/tests/test_reading_problems | offline, estimated, empty, old, future and unreadable times named; every station gives a reading or a problem, never both; the problem is stored on the station and cleared by a good reading; a 0.00 glitch is a problem; before reading_problems.sql the rows are sent without the new columns, with a warning |
| RP1-RP3 | supabase/test/reading_problems_test | the logger records a problem and anyone can read it in jps_latest next to the last good reading; only known problems are accepted; the public cannot change it; the file can be run twice |
| TP102 Why there is no usable level (flood_core) | flood_core data_issue_test | each case has its own reason; a problem after the last good level is shown with that level; an older problem is ignored; a station never heard from still says what JPS shows; rows from before the SQL file still work |
| TP103 Saying why (app) | app data_issue_ui_test | "Not updated" with since when; "Invalid reading" for a sensor offline; a 0.00 glitch with the last good reading; "No JPS levels"; "No data yet" |
| ML16 Results by state | ml/tests/test_train_predict | every test row counted once across states; a station without a state counts as Selangor; Melaka scored on its own stations |
| LG8 (added) Melaka stations | logger/tests/test_stations_file | Melaka site and publicinfobanjir both read, codes as the logger stores them, each station once, state recorded; the Melaka site down still gives publicinfobanjir's stations |
| ML15 0.00 m glitches (history) | ml/tests/test_features | an isolated 0.00 and a small V-shaped spike are removed; a 0.00 the tide crosses or a flat low tide is kept; levels below 0 are kept through cleaning |
| TP101 Levels below 0 | app negative_levels_test | negative levels shown as they are, never "-0.00 m"; a negative reading is compared with the JPS lines as usual (normal level -2.0 m) |
| LG9 JKM relief centres (PPS) | logger/tests/test_jkm_pps | capacity from JKM's percentage full, names tidied, rough or out-of-state positions, other rows never changed, closed centres kept, known capacity kept, JKM's real answer passes the places check |
| LG8 Stations file for training | logger/tests/test_stations_file | thresholds missing, 0 or out of order; too few readings, stuck sensor, always above Alert; Klang entries kept unchanged and first; ml/ accepts the file |
| AR1 Days and files | logger/tests/test_archive | Malaysia days in UTC, file paths, identical rewrites, empty days |
| AR2 Archiving | logger/tests/test_archive | finished days only, catch-up, nothing rewritten, day boundaries |
| AR3 Cleanup | logger/tests/test_archive | only archived days over 30 days old; unarchived days kept and reported |
| AR4 Size check | logger/tests/test_archive | below 300 MB, warning, failure at 400 MB |
| AR5 Export | logger/tests/test_archive | archive + database counted once, archive-only export without a key |
| AR6 Supabase calls | logger/tests/test_archive | delete range, earliest reading, size function |
| SQL9 Readings access | supabase/test/rls_test | only the logger writes and deletes; anyone reads; size check for the logger only; no negative rain |

### Round 3 test plans

| Plan | File | What it checks |
|---|---|---|
| TP31 openrouteservice | routing_test | request address, reply parsing, errors, save/restore |
| TP32 Evacuation route | routing_test | live, saved with age, none, moved away, centre changed, damaged save |
| TP33 Live map | map_test | styles by risk, unknown data, layers, filter, bounds |
| TP34 Operations map | map_test | staff only, shelters, warehouses, risk stations |
| TP35 Forecast file | forecast_test | valid file, practice flag, damaged files |
| TP36 Forecast line | forecast_test | rise/stay/fall wording, boundaries, worst case, steady band |
| TP37 Refusing forecasts | forecast_test | too old, future, download failure, absurd values |
| TP38 Reasons | forecast_test | wording per input (incl. upstream), top three, tiny impacts dropped, missing upstream not shown |
| TP39 Contract | forecast_test | app reads the file the Python pipeline wrote |
| TP40 Regression | regression3_test | forecast/map/route do not change other functions |
| ML1-ML6 | ml/tests | cleaning, features, no leakage, time split, beats baseline, explanation adds up, pipeline |
| ML7 Upstream inputs | ml/tests/test_features | averages, missing upstream station, no leakage, station file checks |
| ML8 Straight-line baseline | ml/tests/test_features | continues a rise, ignores tiny changes, not a model input |
| ML9 Baseline comparison | ml/tests/test_train_predict | straight-line results reported and beaten on practice data |
| ML10 Upstream explanations | ml/tests/test_train_predict | upstream inputs in forecast.json, Klang file runs end to end |
| ML11 Classification metrics | ml/tests/test_train_predict | AUC on known cases, binary confusion matrix adds up and matches recall/precision, F1, 4-level matrix, model ranks rises better than no change |
| ML13 Weighted tree ensemble | ml/tests/test_train_predict | four members, weights sum to 1 and come from validation, explanation adds up exactly, ensemble = weighted average of members, model files saved |
| ML12 Model comparison | ml/tests/test_compare | at least 10 methods on the same test rows and metrics, LSTM/GRU scored or marked skipped, baselines match `evaluate`, too little data refused, `comparison.json` written |
| ML14 Same time one cycle ago (tide) | ml/tests/test_features | values use only readings 12/9 and 25/22 hours old; on an exact 12-hour tide they equal the next 3 hours' change; empty until enough history |
| TP38 (added) | flood_core forecast_test | wording of the two new inputs; the contract fixture regenerated from the pipeline, so every input it writes has app wording |

## Round 4: household details lock (security)

Public users can lock **My household** with their phone's own fingerprint, face or PIN.

| Rule | Where |
|---|---|
| First visit asks "Lock your household details?" with a "Don't ask me again" box | `HouseholdLockService` (flood_core) |
| Said no without ticking the box: asked again the next time the page is opened | same |
| Agreed: never asked again; the phone's prompt (fingerprint or PIN) is shown instead | same |
| One successful check unlocks it until the app is closed | same |
| Phone has no screen lock: told how to set one up, or "Skip for now" (until the app is closed) | same |
| Settings switch turns it on or off; turning off needs the fingerprint/PIN first | same |
| Phone prompt, saving on the phone, screens | `app/lib/security/`, `app/lib/main.dart` |

The lock only protects the page on the phone. The data itself is still protected by
Supabase login and row level security.

### The Flutter app: `app/`

    cd app
    flutter pub get
    flutter test
    flutter run        (with your Android phone plugged in, USB debugging on)

The fingerprint prompt only works on a real phone. In a Windows or web preview the
page opens without the lock.

Android setup for the prompt (already done unless noted):
- `USE_BIOMETRIC` permission in `android/app/src/main/AndroidManifest.xml`.
- `MainActivity.kt` must extend `FlutterFragmentActivity` (edit by hand, see below).
- Phones on Android 8 or older also need an AppCompat launch theme in `res/values/styles.xml`.

`android/app/src/main/kotlin/com/example/flood_app/MainActivity.kt` must contain:

    package com.example.flood_app

    import io.flutter.embedding.android.FlutterFragmentActivity

    class MainActivity : FlutterFragmentActivity()

### Round 4 test plans

| Plan | File | What it checks |
|---|---|---|
| TP41 Household lock rules | packages/flood_core/test/household_lock_test | first ask, don't-ask box, ask next time, once per app start, failed check, no phone lock, unsupported device, damaged saves |
| TP42 Lock Settings switch | packages/flood_core/test/household_lock_test | on/off, turning on after saying no, relocks at once, fingerprint/PIN needed to turn off |
| TP43 Lock screens | app/test/widget_test | question, prompt, failed prompt, don't-ask box, set-up message, Settings switch |

## Round 6: staff areas, live data, push alerts, safe routing

### Staff areas (who sees what)

| Role | Works in | Damage reports |
|---|---|---|
| Super Admin | every district | sees and reviews all |
| Coordinator | one district (`assigned_district`) | sees and reviews their district |
| Field Officer | one resource point and the centres it supplies | sees their point's district, cannot review |

- Districts are the 9 Selangor districts in the JPS spelling (`KLANG`, `PETALING`, ...).
  Resource points and relief centres must have one.
- A damage report's district comes from the nearest JPS station within 25 km, worked out
  by the database (the reporter cannot choose it). No station that close: Super Admin only.
- Same rules in the app (`StaffSession.covers...`, `AccessControl`) and in the database
  (`supabase/staff_districts.sql`).

### Push alerts (phone notifications, even with the app closed)

- The phone signs in to Supabase anonymously (no account), registers its Firebase token
  and sends its rules: every saved area at the "Notify me from" level, plus any river
  heights set on a station page ("Alert me at a river level").
- Every 15 minutes Supabase itself (pg_cron, not GitHub) calls the Edge Function
  `send-alerts`, which asks the database what is due (`alerts_tick`) and sends it with
  Firebase Cloud Messaging (free).
- When to notify (same in `AlertRules` in flood_core and in `alerts.sql`): when a rule first
  becomes true; again whenever the river moves up a level; every 45 minutes while at
  Danger; once gone for 60 minutes it starts again; height alerts have a 0.10 m buffer once
  they have fired; readings over 3 hours old change nothing. A send that fails is retried
  on the next run.

### Routing without a key in the app

The Edge Function `route` holds the openrouteservice key and checks the phone's login.
Limits (`routing.sql`): each phone 6 a minute and 60 a day; everyone 35 a minute and 1,800 a
day (the free plan allows 2,000 a day, 40 a minute). It uses the new address
`api.heigit.org` (the old `api.openrouteservice.org` was switched off on 28 Sep 2026).
Academic projects can apply for a larger free plan at https://openrouteservice.org/plans/.

### Setup (once, in this order)

1. **Database.** Supabase -> SQL Editor: run `supabase/staff_districts.sql`, then
   `supabase/alerts.sql`, then `supabase/routing.sql` (after `schema.sql` and
   `readings.sql`). Run the query at the end of `staff_districts.sql` and give every row
   it lists a district.
2. **Anonymous sign-ins.** Supabase -> Authentication -> Sign In / Providers -> turn on
   "Allow anonymous sign-ins".
3. **Firebase (free plan).** At https://console.firebase.google.com create a project, add
   an Android app with package name `com.scenery9.floodready`, and download
   `google-services.json` into `app/android/app/` (it is in `.gitignore`; the repository
   is public). Then Project settings -> Service accounts -> Generate new private key. That
   JSON file is a secret: never commit it or paste it in chat.
4. **Secrets for the Edge Functions.** Supabase -> Edge Functions -> Secrets, add:
   - `ORS_API_KEY`: your key from https://account.heigit.org
   - `FIREBASE_SERVICE_ACCOUNT`: the whole service account JSON from step 3
   - `ALERTS_CRON_SECRET`: a long random text (at least 20 characters), e.g. in
     PowerShell `[guid]::NewGuid().ToString() + [guid]::NewGuid().ToString()`
5. **Deploy the two functions** (needs Node.js; in the repository folder):

       npx supabase login
       npx supabase link --project-ref YOUR-PROJECT-REF
       npx supabase functions deploy route --no-verify-jwt
       npx supabase functions deploy send-alerts --no-verify-jwt

   `--no-verify-jwt` is intended: `route` checks the login itself (through the database)
   and `send-alerts` checks `ALERTS_CRON_SECRET`.
6. **Schedule.** Put your Project URL and the same `ALERTS_CRON_SECRET` into
   `supabase/alerts_schedule.sql` (do not commit it with the real secret), and run it in the
   SQL Editor. The end of that file shows how to check the runs.
7. **App.** `app/secrets.json` (in `.gitignore`) becomes:

       {
         "SUPABASE_URL": "https://YOUR-PROJECT-REF.supabase.co",
         "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_..."
       }

   (the old `ORS_KEY` line is no longer used; remove it). Then `flutter pub get` and run.
   With these two values the app shows live JPS stations (Klang river by default) and
   offers More -> Notify me from -> "Turn on phone notifications". Without them it runs on
   sample data exactly as before, with push and in-app routes off.

### Limits to know

- An alert can arrive up to about 30 minutes after the river changes: JPS updates, the
  GitHub logger (sometimes late), then the 15-minute check. Not a replacement for official
  JPS/NADMA warnings; the app says so.
- Relief centres and the AI forecast in the app are still sample data. Staff screens are not
  built yet (the rules and the database are).
- Push is set up for Android only (iPhone needs an Apple developer account and
  `GoogleService-Info.plist`).
- Each phone is an anonymous user in Supabase Authentication; reinstalling the app makes a
  new one; when the same Firebase token registers again the old one stops getting alerts.
- Free Supabase pauses after 7 days without database activity; the logger's 15-minute
  writes keep it active.

### Round 6 test plans

| Plan | File | What it checks |
|---|---|---|
| TP24 My Alerts (updated) | flood_core personalise_test | first alert, level up, Danger every 45 min, 60-min reset, 0.10 m buffer, old data |
| TP15-16 Roles (updated) | flood_core access_staff_test | officers no longer review; coordinator needs a district, officer a resource point |
| TP63-67 Staff areas | flood_core staff_area_test | district names, points/stock/centres by area, damage reports by area, nearest-station district, overview |
| TP68 Anonymous sign-in | flood_core live_push_test | one sign-in, session kept, refresh, new sign-in when refused, errors |
| TP69 Live stations | flood_core live_push_test | one download, reuse for a minute, odd JPS data, server errors |
| TP70-71 Push registration | flood_core live_push_test | rules sent, retry after an expired login, height alerts on the phone |
| TP31 Routing (updated) | flood_core routing_test | app calls its own function, no key sent, error replies |
| TP72-73 Notifications UI | app push_test | not set up, permission, rules sent, blocked, retry, river-level alert box |
| SQL10 Staff areas | supabase/test/rls_test | every table limited by district / resource point; district set by the database |
| AL1-AL4 Push rules | supabase/test/alerts_test | access, sync, the same timing cases as TP24, failed sends retried, token clean-up |
| RT1 Route limits | supabase/test/routing_test | per-phone and total limits, old requests removed |
| EF Edge Functions | supabase/functions/tests | cron secret, Firebase JWT signature, grouping, retries, route validation, no key leaked |

Edge Function tests: `cd supabase/functions` then `node --test tests/*.test.ts` (Node.js 22.18
or newer). Database tests now run three files: `cd supabase/test`, `npm install`, `npm test`.

## Round 7: easier alerts, offline route guide, flood reports, headcount

Improvements from comparing the app with the reference app's walkthrough. The aim: no typing
where a button can do, and no setup before alerts work.

- **Alerts with no setup.** Saved areas, the river station nearest the user and stations within
  10 km are checked at the "Notify me from" level, which is now **Warning** by default. The
  app asks for notification permission once at first launch. Home shows the app name at the
  top (no banner); *More > Alerts near you now* lists one row per station (not a
  log of readings), plus what the AI expects to reach Warning or Danger within 3 hours.
  Push rules now include the nearest station (only from the phone's real location).
- **River-level alert without typing.** The station page offers the station's own JPS
  Alert / Warning / Danger heights as buttons (Warning suggested). Rain gauges get no
  river-level alert. Heights typed in an older version still show and can be removed.
- **Route guide.** Every road route is kept on the phone (last 3 centres). Home saves the
  route to the nearest open centre in the background, so it works without internet. The page
  says when it was saved, warns after 1 hour, and has *Update route from where I am*. Steps
  are worded by the app from the step type, so they read in English, Malay and Chinese. A
  large *Next step* card has Read aloud. River stations at Warning/Danger within 1 km of the
  route are shown as a warning, and centres over 10 km away get a reminder that closer ones
  may open.
- **Station lists by distance.** Rain and River layers on Centres: *Near me / Highest risk*,
  5 / 10 / 30 km buttons, distance and age on each row, a % bar towards the next level, the
  AI trend, and a star to save a station without opening it. With no saved areas, Home shows
  the station nearest the user with a Save button.
- **Report flooding** (Home button, More > Reports): *Flooding here now* or *Damage*; place
  from the phone or a pin on the map (shown as "Near Kg. Awat, Segamat", never coordinates);
  time as Now / 1 hour ago / 3 hours ago / Yesterday / Pick a date (last 60 days); water depth
  as Ankle / Knee / Waist / Chest / Not sure; damage type and how bad as buttons. *My reports*
  shows the officer's decision. A retry after a network failure is never counted twice.
- **"Tell this centre we're coming"** (Centres and route page): people coming, then the same
  − / + groups as the household form (babies or toddlers, children, adults, aged 60+; together
  never more than the people coming), wheelchair or walking aid, pets, and on/off switches
  for daily medicine and oxygen or a machine that needs power. Filled in from the household
  details (behind the household lock); other needs as buttons (wheelchair access, formula,
  diapers, cold medicine, other). Then *On the way / Arrived / Left the centre*; a headcount stops
  counting after 72 hours or when "Left" is tapped. If the chosen centre is not on the
  server (sample centres), the server picks the nearest open centre with space.
- **Location like a typical app.** When the app opens and location is not allowed yet,
  FloodReady first explains why (nearest station, alerts near you, closest centre), then the
  phone's own pop-up appears only after *Allow location*. *Not now* asks again next time
  unless *Don't ask me again* is ticked. Once allowed (even "Only this time"), the app uses
  location every time it opens; if Android's permission has since ended, only the phone's
  pop-up shows, never FloodReady's screen again. A refused-for-good permission is
  remembered, so the button opens the phone settings instead. *More > Use my location
  automatically* turns it on or off; off means GPS is not used and nothing is asked. Pull
  to refresh, the 15-minute reload and coming back to the app never show a pop-up.
- **Household form.** The people total stays as it was; under it, − / + for babies or
  toddlers, children, adults and aged 60+ ("2 of 4 counted"; + turns off when everyone is
  counted, and lowering the total takes people off the groups). Separate − / + for wheelchair
  or walking aid and for pets; switches for daily medicine and oxygen or a machine.
- **Prepare.** Safety tips (call 999 if you cannot leave, do not walk or drive through flood
  water, go to the highest floor if trapped) are tinted cards with an icon, not tick boxes,
  and are not counted. The 999 card has a one-tap *Call 999* button that opens the phone app.
  The Warning go-bag item lists *What to bring*, with extra lines for the household (medicine,
  spare battery for oxygen, baby items, glasses, walking aid, pet food).
- **Same numbers everywhere.** The River list badge shows the level now (like Home, the
  station page and saved areas). Rain is shown with one decimal on the map and in lists, and
  distances with one decimal.
- **Short station lists.** River and Rain rows show only the name (full width), the status
  and reading ("19.97 m ↑", the arrow from the AI forecast kept on the same line), distance
  and age, and for rivers "91% to Warning (8.20 m)" with a bar. The forecast and other details
  are on the station page (tap the row). On Home the forecast card shows "2 cm above the
  Danger line" smaller on its own line.
- **Smaller changes.** Add an area:
  nearest stations first and district buttons (search is last). Share opens WhatsApp or
  SMS directly. Emergency contact can be chosen from the phone's contacts. Centres show
  the drive time once known, an *Open with space only* filter, and a Call button when a
  centre has a phone number. Data reloads every 15 minutes while the app is open and when
  it comes back to the front.

### Setup (once)

1. **Database.** Supabase > SQL Editor: run `supabase/public_reports.sql` after the files in
   Round 6, then `supabase/household_groups.sql` (age groups, pets and health needs in the
   headcount). Without Supabase the app keeps reports and the headcount on the phone and says
   staff will not see them.
2. **App.** `flutter pub get` (new package: `flutter_native_contact_picker`, which uses the
   phone's own contact screen and needs no contacts permission).

### Limits to know

- The relief centres in the app are still sample data, so a headcount sent from the live
  build goes to the nearest centre the server knows. `reported_people()` gives per-centre
  totals for the staff screens (now the practice admin dashboard, Round 12).
- Expected alerts come from the AI forecast and are shown in the app only; push messages are
  still sent for official JPS levels.
- Hazards near the route use river stations within 1 km; they do not mean the road is closed
  or open.

### Round 7 test plans

| Plan | File | What it checks |
|---|---|---|
| TP80-86 | flood_core round7_test | step types, saved routes, hazards near a route, current step, level buttons, active alerts, nearest station, lists by distance, household counts, report and headcount rules, phone-only and Supabase versions |
| TP72-74 | app push_test | default Warning level, nearest station in push rules, first-launch question, level buttons instead of a height box |
| TP75-79 | app round7_ui_test | app name on Home and Alerts page from More, saved route without internet, steps in Malay, drive time, open-only filter, reports, headcount groups within the total, household − / +, safety cards and Call 999, go-bag list, contact picker, near-me list and star |
| TP87 | flood_core location_consent_test | explain first, phone pop-up only after agreeing, "Only this time", Don't ask again, blocked, More switch |
| TP88 | app location_test | the same rules on screen: question, Allow, Not now, next launches, no pop-up on refresh, More switch, blocked |
| RP1-RP2 | supabase/test/reports_test | sightings, retries, time limits, district, review cannot change a report; headcount centre choice, needs, age groups within the total, pets, status, 72-hour expiry, who sees what |

Run as before: `dart test` in `packages/flood_core`, `flutter test` in `app`,
`npm test` in `supabase/test` (now four files).


## Round 8: relief centres from a file, Melaka

- **Relief centres are real now.** The live build reads them from Supabase instead of the
  sample list. They are kept in `places/centres.csv` and `places/resource_points.csv`, one
  row per place (see `places/README.md`). Pushing a change to `places/` runs
  *Upload relief centres and resource points* (`.github/workflows/places.yml`), which checks
  every row and then makes Supabase match the files. The last list is kept on the phone, so
  Centres and the route guide work without internet.
- **Starting data.** The 5 centres the FloodWatch app showed (4 in Selangor, 1 in Melaka),
  with FloodWatch's hand-picked positions (marked checked) and estimated capacities (the app
  says "estimate"). Resource points: FloodWatch's 2 made-up depots, named DEMO.
- **Unchecked positions.** A centre with `location_checked = no` is listed, but has no map
  pin and no in-app route, is never suggested as the nearest centre or picked automatically for a headcount,
  and Google Maps searches for it by name.
- **Melaka.** The logger also reads the JPS Melaka pages (river level and rainfall, with the
  map positions from the page) every 15 minutes. JPS Melaka updates about once an hour.
  If its website blocks GitHub's servers or changes its layout, the run shows a warning and
  Selangor is still logged. Melaka's three districts (ALOR GAJAH, JASIN, MELAKA TENGAH) are
  added for staff areas and reports; the station page says "JPS Melaka data".

### Setup (once, in this order)

1. **Database first.** Supabase > SQL Editor: run `supabase/places.sql` (after all earlier
   files). The logger sends the new `state` column, so it fails until this has run.
2. **Push** to `main`. The upload workflow runs and loads the places (it uses the logger's
   secrets). Check it in the Actions tab; *Run workflow* there runs it again.
3. **App.** Nothing new to install.

- **Route guide: one step at a time.** The route page shows the steps in one list. One
  step is highlighted (large print, in colour, its stretch of road drawn stronger on the map);
  the others are greyed out. *Next* moves the highlight down, *Back* moves it up, and tapping a
  greyed-out step jumps to it. The map moves to that step, and with Read aloud on the step is
  read out. The highlight starts at the step for where the phone is and follows the phone
  until a step is chosen by hand; *Update route from where I am* lets it follow again.

### Round 8 test plans

| Plan | File | What it checks |
|---|---|---|
| LG5 | logger test_melaka | Melaka pages: names, districts, positions, thresholds, rain since midnight and last hour; stale and empty readings skipped; blocked site or new layout only a warning |
| PL7-PL9 | logger test_places | the files in `places/` are valid; every mistake listed with its line; positions outside the state; upload adds, updates, links depots, removes, and reports a centre still in use |
| PL1-PL6 | supabase/test/places_test | codes, districts, staff cannot change file rows but can record occupancy, loader deletes, headcount skips unchecked centres, Melaka stations and districts |
| TP89-TP90 | flood_core round8_test | centres from Supabase, old rows, broken rows, kept on the phone without internet, read-only, Melaka districts and station state |
| TP91 | app round8_ui_test | unchecked centre listed without route or suggestion, Google Maps by name, estimated capacity |
| TP92 | flood_core round8_test | each step's stretch of road; highlight follows the phone until chosen by hand; Next / Back stop at the ends |
| TP93 | app round8_ui_test | Next / Back / tap a step move the highlight, read aloud only when Read aloud is on, each step shown once |
| TP94 | app round8_ui_test | Add an area: State dropdown starts on the nearest station's state; District dropdown lists only that state's districts and resets when the state changes |
| TP95 | app round8_ui_test | A centre over 150 km away (the route server's limit) gets "too far for a route in the app" and Google Maps, with no request to the server |
| TP96 | app round8_ui_test | Home card for a saved rain-only station leads with the rain ("Very heavy rain", "Rain gauge only, no river reading") instead of "No recent data" |

Run as before: `dart test` in `packages/flood_core`, `flutter test` in `app`,
`npm test` in `supabase/test` (now five files), `python -m pytest` in `logger`.


## Round 9: security pack (signed forecast, encryption) and the family / shelter / triage database

- **Signed forecast.** The forecast job signs `forecast.json` with Ed25519 and uploads
  `forecast.json.sig` next to it (`ml/flood_ml/sign.py`; `run.py` signs when
  `FORECAST_SIGNING_KEY` is set). The app uses a real forecast only when the signature is
  valid for a key built into the app (`SignedForecastSource`); otherwise it keeps the
  practice forecast. No key is trusted yet, so nothing changes for users until the key is
  made (docs/forecast-switch-plan.md, step 2b). The signed bytes start with
  `FloodReady forecast.json v1\n`, so a signature made for anything else is never accepted.
- **AES-256-GCM helper** (`flood_core/lib/src/security/`): random 96-bit IV per message,
  tag checked before anything is returned. Family location uses it with the family key from
  the invite link's `#fragment` (never sent to a server), and binds each ciphertext to its
  family, person and key version.
- **Crypto library.** `flood_core` now depends on the `cryptography` package (pure Dart,
  vetted implementations) instead of hand-written cryptography.
- **Database (run after reading_problems.sql, in this order):**
  - `security.sql`: pgcrypto encrypts headcount free text and staff phone numbers with a
    key kept in Vault. Read back only through functions that apply the same "who may see"
    rules as the row level security.
  - `family.sql`: family of up to 10 people with and without phones, no duplicates (a phone
    number already on the list links that person); everyday sickness only (fever, flu,
    asthma, cough, stomach ache); any member with the app can register the family at a
    centre, but only one active registration per family (a unique index enforces it);
    location sharing with consent, chosen viewers, 24-hour limit, ciphertext only; renewing
    the invite changes the key version and deletes old locations.
  - `shelter.sql`: centre allocation that keeps a family together, respects capacity
    (including families on the way) and wheelchair ramps, avoids centres over 90% full and
    river gauges above normal, and says why; supplies needed vs in stock per resource point.
  - `report_triage.sql`: 3 reports per hour per phone; credibility 0-100 (JPS readings near
    the pin + other phones nearby), CORROBORATED only when the reporter was within 5 km;
    500 m / 30-minute clusters for staff.
- RLS policies already used `(select auth.uid())` everywhere; the new ones do too.
- Not done yet: app screens for family, check-in and location; the Python MILP benchmark;
  the 10,000-report load test against the real Supabase project.

### Round 9 test plans

| Plan | File | What it checks |
|---|---|---|
| TP97 | flood_core security_test | signature by a trusted key accepted; one changed character, extra space, CRLF, attacker key, attacker key id, no prefix, malformed files rejected; no key trusted yet |
| TP98 | flood_core security_test | tampered, unsigned or wrongly signed forecast falls back to practice |
| TP99 | flood_core security_test | AES-256-GCM matches NIST/McGrew-Viega test case 14; random keys and IVs; wrong key, data or byte fails the same way |
| TP100 | flood_core security_test | invite link keeps the key in the #fragment; bad links refused; location round trip; a row moved to another person, family or key version does not open |
| TP101 | ml test_sign | Python makes the same signature as an independent implementation (Node); changed bytes and other keys fail |
| SEC1-SEC2 | supabase/test/family_test | only ciphertext stored; owner and covering staff read it, others not; client bytes ignored; wrong key fails closed; no key refuses; staff phone |
| FAM1-FAM6 | supabase/test/family_test | roster, no duplicates, 10-person limit, who changes what; any member registers, one active registration, Edit existing; consent, viewers, outstation, ciphertext-only table; new invite, remove, leave |
| SH1-SH6 | supabase/test/shelter_triage_test | full and no-ramp halls passed over with reasons; 90% rule; own choice; people on the way count; hazard; supplies vs stock and who sees it |
| TR1-TR4 | supabase/test/shelter_triage_test | JPS fact support (river, rain), consensus by type and similar text, 5 km rule; 3/hour; client score ignored; clusters; 10,000 reports clustered in about 0.35 s on PGlite |

Run as before: `dart test` in `packages/flood_core`, `flutter test` in `app`,
`npm test` in `supabase/test` (now eight files), `python -m pytest` in `ml` and `logger`.

## Round 10: next-hour forecast, longer level history, recent references (29 Nov 2026)

- **ML (`ml/flood_ml/`).** New inputs `level_change_6h` ... `level_change_36h` (every 3 h) as two
  candidate sets ("+ level 24h", "+ level 36h"; `features.py`, `train.py`). A second model forecasts
  the next hour (`TARGET_1H`), chosen and scored like the 3-hour one (`run.py`, `train.evaluate`
  now takes the target and horizon), saved in `output/next_1h/` and written to `forecast.json` as
  `next_1h` per station (`predict.py`). The residual correction is offered only when rain history
  or forecast inputs have values. Input sets renamed: "observed only" → "measured level + rain".
- **Report charts.** `run.py` writes `test_predictions.csv`; `plot_predictions.py` draws forecast
  vs real change (1 h, 3 h) and one station's timeline into `docs/report/figures/`.
- **flood_core / app.** `NextHourForecast` read from `next_1h` (a broken one is dropped, not the
  file); shown under the Now → Later boxes and read aloud; wording for the 6-36 h inputs; flood
  chance groups them under "river trend". Practice and sample forecasts include a next-hour value.
- **Docs.** `how-the-model-works.md` (new); `literature.md` and `references.md` rewritten with
  2023-2026 papers (2 foundational older ones kept); daily update for 29 Nov.

### Round 10 test plans

| Plan | File | What it checks |
|---|---|---|
| ML15 | ml test_features | level history every 3 h (6-36 h) and the next-hour target; no value without enough history |
| ML16 | ml test_plot_predictions | the timeline station is the one that moved most, among well-covered stations without a sensor jump |
| TP102 | flood_core forecast_test | `next_1h` read, one hour after the reading; missing, broken or implausible ones dropped while the 3-hour forecast stays |
| TP103 | flood_core forecast_test | "River rose 0.50 m in the last 9 hours" wording for the 6-36 h inputs |
| TP104 | app round7_ui_test | next-hour line under the gauge and in Read aloud |

## Round 11: Weather page with MET Malaysia rain radar (30 Nov 2026)

- **App.** The Home shortcut *How the AI works* is replaced by **Weather**
  (`app/lib/screens/home/weather_screen.dart`, `feature_grid.dart`). It shows MET Malaysia's
  latest rain radar picture (`https://www.met.gov.my/data/radar_malaysia.gif`, `radar_peninsular.gif`,
  `radar_east.gif`). It opens on the user's region (east of 107°E: Sabah & Sarawak, otherwise
  Peninsular; all of Malaysia without a real location), switches between the three, and pinches to
  zoom. Refresh adds a time to the address so the phone does not reuse its saved copy. If the picture
  fails, it offers MET's own radar page. *How the AI works* stays in More and on the forecast
  explanation page. No new packages.
- **Next 3 hours (nowcast).** A *Now / Next 3 hours* switch. *Next 3 hours* plays
  `https://www.met.gov.my/data/swirl-latest.gif` (MET's RaINS / SWIRLS nowcast blended with its
  MMD-WRF model): 24 pictures of all of Malaysia, about 1 s each, from the radar now ("Observed")
  to about 3-4 hours ahead ("Nowcast"), 1801 x 783, about 7.7 MB. It plays as MET made it, with no
  pause (chosen to keep it small); the page warns about the data used. MET keeps no past radar
  pictures (`/data/` is closed), so there is no replay of the last hour.
- **Opening view.** Every picture opens zoomed so its height fills the phone's tall frame, centred
  on the user's location; pinch out to see the whole picture and MET's colour key. The pictures have
  no coordinates, so each one's place-to-pixel conversion (one known point plus pixels per degree,
  `RadarRegion.pixelOf`) was measured by hand from known places (Kuala Lumpur, Johor's tip, Kudat,
  Singapore, Kota Kinabalu, Tawau) and checked by plotting 11 towns on each picture: within a few
  km, roughly 10-25 km at worst. Good enough to centre the view, not for a "you are here" dot. If
  MET changes a picture's size or layout, these numbers must be measured again. Without a real
  location, or when the user is off that picture, the view starts at the middle of the map.
- **When pictures update.** MET's newest pictures are fetched each time the Weather page opens and
  when Refresh is tapped (a new time in the address skips the phone's saved copy). Switching
  Now / Next 3 hours or region within one visit reuses what is already loaded. Nothing updates by
  itself while the page stays open: a timed refresh was left out on purpose, as the nowcast costs
  about 8 MB a time. The time printed on each picture shows its age. MET's own update interval is
  not published; one check found the radar pictures about 10 minutes old.
- **Why pictures, not map data.** MET publishes radar only as flat pictures with the map, colour key
  and time drawn in (one frame, 826 x 640, about 140-230 KB). Its API (api.met.gov.my) and
  api.data.gov.my have no radar. So the radar cannot be laid over the street map, and it is not a
  model input.
- **Limits.** The picture addresses are not a promised API and may change. MET's copyright notice
  needs its written permission for commercial reuse; this project is non-commercial and credits
  MET Malaysia on the page, and permission should be asked before any public release.

### Round 11 test plans

| Plan | File | What it checks |
|---|---|---|
| TP105 | app round7_ui_test | Home shortcut grid now includes Weather instead of How the AI works |
| TP107 | app round7_ui_test | Weather opens on the user's region, switches region, shows the fallback offline, Next 3 hours shows the nowcast without the region switch; opens zoomed to the tall frame centred on the user; place-to-picture positions; region chosen from location (KL, Kuching, Kota Kinabalu, refused) |

## Round 12: relief centre admin dashboard and evidence-backed supply list (30 Nov 2026)

- **Opening it.** More → *Relief centre staff* (above *About this app*), tapped 5 times, each tap
  within 2 seconds of the last. One tap only says "For relief centre staff only". This hides the
  dashboard from the public; it is not a lock (staff sign-in and the database rules are).
- **Same centres as the public side.** The dashboard reads the app's own relief centre list (the
  one the Centres tab shows). Sample mode: it works on that very list, so opening, closing,
  arrivals or a new centre show on the public side when the dashboard closes. Live mode: the
  Supabase list is read-only from a phone, so it works on a copy. A new centre is marked "map pin
  not checked" (listed for the public, no route). The phone's own *We're coming* headcount is
  included as a real family; other families, stores and stock are practice data.
- **Dashboard** (`app/lib/screens/staff/staff_dashboard.dart`, mobile, three tabs):
  - *Overview*: four tiles that open details: *Centres open* → Centres (Open filter), *People
    sheltered* → people per centre and the families coming, *Centres full* → Centres (Full
    filter), *Supplies short* → Supplies (short only). *Needs attention* is grouped: hall
    capacity (full, 90%+, map pin not checked), supplies short, stock expiring within 30 days,
    families with special needs coming.
  - *Centres*: All / Open / Full / Closed filter; add (name, capacity, supplying store), open /
    close (asks first when people are still recorded), Arrived / Left and set the count, families
    coming (babies, elderly, sanitary pads, wheelchair), *Find centres with space* for a family of N,
    delete an empty centre.
  - *Supplies*: per store, needed vs in stock for 1, 3 or 7 days; *Cook at centre* or *Meal packs*;
    needs also in packs ("347 kg (35 × 10 kg bag)"); *Show only what is short*; received, given
    out (never below zero), move to another store; each supply shows its target and its studies.
  - *Add stock*: supply type (fills the item name in each time it changes, unless the user typed
    their own); size menu for supplies with packs (rice 10 kg / 5 kg bag or loose kg; water 1.5 L /
    500 ml / 5 L bottle; pads pack of 24; oil 1 L; sugar 1 kg); − / + buttons where a tap adds 1
    and holding keeps adding faster (1, then 5, 10, 50); item name optional.
- **Who are they?** (household form and *We're coming*): the four age groups must add up to the
  people living there / coming before Save / Send work (the "x of y counted" line turns amber with
  "must add up to y" until they do). A fifth row asks how many need sanitary pads, at most the
  adults and 60+; it comes down by itself when adults or 60+ are lowered. Profiles saved before
  (no age groups) still load and are asked again. `HouseholdProfile.padUsers` / `groupsMatch`,
  `HeadcountDraft` / `MyHeadcount.padUsers`, `HeadcountEntry.padUsers`, `HeadcountRow.padUsers`;
  the services refuse groups that do not add up and pads beyond adults + 60+. (A first version
  asked female and male; it was replaced by this question the same day.)
- **Backend** (`packages/flood_core`):
  - `ReliefSupplies` (`models/relief_supplies.dart`): 24 supplies, 17 with a target, each linked to
    the studies below, with pack sizes and, for food, the plan (cook or meal packs) they belong to.
    `InventoryItem.supplyId` tags stock (like `inventory_items.supply_kind`).
  - `ResourceService.supplyCheck(days, plan, babies, elderly, reducedMobility, padUsers, registered)`,
    `changeQuantity` (received / given out), `transfer` (between stores, joining a matching line).
  - `EvacuationService.nearest(space: n)`: open centres with room for a whole family.
  - `staffPasswordProblem` (8+ characters, capital, small letter, number, symbol),
    `StaffLoginService` and `supabaseStaffSignIn` (Supabase Auth password sign-in as
    `<username>@staff.floodready.invalid`, then the staff profile). Not in the app yet.
- **Database** (`supabase/relief_supplies.sql`, after `shelter.sql` and `security.sql`):
  `headcounts.pad_users` (at most adults + elderly), `submit_headcount` (age groups must add up to
  the total, or be 0 for older app versions) and `headcount_json` with it; `supply_kind` uses the app's ids; `shelter_supply_demand` gives every
  target for one day, a new `plan` column (`all`, `cook`, `meal_packs`), and skips expired stock.
  Old `water_l` / `first_aid_kit` stock is renamed; old pack kinds are kept but untagged.
- **Targets.** drinking water 3 L per person per day (1.5 L, 500 ml or 5 L bottles); food either as cooked meal
  packs (3 per person per day) or cooked at the centre: rice 350 g (a 10 kg bag feeds about 28
  people a day, a 5 kg bag about 14), 1 can of fish or meat, at most 1 pack of instant noodles,
  25 ml cooking oil and 20 g sugar per person per day; biscuits 1 pack per person per day; soft
  food: rice porridge or instant oats 2 packs and milk powder or a high-protein drink 1 sachet per
  person aged 60+ per day, infant cereal or mashed porridge 2 sachets per baby (6 months to 3 years)
  per day; 1 blanket, 1 mattress and 1 toiletries kit per person; **sanitary pads 24 (one pack) per
  person who needs them (asked per household, at most its adults and 60+), and 12 (half a pack)
  for each person at the centre who did not register**; diapers 6
  per baby per day; 1 wheelchair per person who needs one.
  - Rice: Sphere plans 2,100 kcal a day; with about 60% from rice that is about 1,260 kcal = 350 g
    uncooked rice (3.6 kcal per g). Shelter meals after the 2024 Noto earthquake gave only about
    1,295 kcal and 47.8 g protein a day (Sakamoto 2024), so the plan keeps full energy and adds a
    can of fish or meat a day for protein (Sakamoto 2024b: poor protein quality, too little fat).
  - Soft food: older evacuees were short of energy and protein and some have swallowing problems
    (Sakamoto 2024, Sato 2025): porridge or oats cooked soft with egg, fish or milk, plus a milk or
    high-protein drink. Babies 6 months+: age-appropriate complementary food, not ultra-processed,
    prepared with clean water (Bilgin 2024, Kennedy 2026); under 6 months, breastfeed; formula only
    after a health check.
  - Instant noodles are capped at 1 pack a day as a quick meal, not instead of rice and protein.
  - Pads, diapers, soft food and the noodle cap are planning figures; staff can change them.
- **Evidence** (DOIs checked on Crossref):

| Study | DOI | Supports |
|---|---|---|
| Radzuan & Abdul Latib 2025, PPS operations, Kuala Nerus | 10.6007/IJARBSS/v15-i7/25700 | tents, mattresses, mats, blankets, diapers, toiletries; 3 meals a day; paracetamol; registration counter; space for big families and elderly |
| Radzuan & Abdul Latib 2025, PPS and psychosocial well-being | 10.6007/IJARBSS/v15-i7/25699 | food, water, bedding, medicine; crowding hurts infants, elderly, single mothers, special needs |
| Safajou et al. 2023, Nursing Open | 10.1002/nop2.2044 | women's health items; formula only on request |
| Al-Mamun et al. 2025, Frontiers in Public Health | 10.3389/fpubh.2025.1538447 | sanitary pads and soap, given privately |
| Goel et al. 2026, BMC Public Health | 10.1186/s12889-026-28076-8 | clean drinking water; timely staple food; meal variety dropped |
| Balasuriya et al. 2024, Disaster Med. Public Health Prep. | 10.1017/dmp.2024.136 | shelters need a counselling contact |
| Sakamoto et al. 2024, Nutrients 16(12) 1904 | 10.3390/nu16121904 | shelter meals ~1,295 kcal and 47.8 g protein a day, too little for older adults |
| Sakamoto et al. 2024, Nutrients 16(23) 4185 | 10.3390/nu16234185 | poor protein quality (DIAAS < 1.00) and too little essential fat in all 11 shelter foods |
| Kennedy et al. 2026, Proc. Nutrition Society | 10.1017/S0029665126102171 | formula without needs check undermines breastfeeding; baby foods often wrong age or ultra-processed |
| Bilgin & Karabayir 2024, Turk. Arch. Pediatr. 59(2) | 10.5152/TurkArchPediatr.2024.23184 | formula only after assessment; complementary food from 6 months, safely prepared |
| Sato et al. 2025, Urban Resilience and Sustainability 3(2) | 10.3934/urs.2025006 | plan food for swallowing problems, allergies, infants and chronic illness |
| Sphere Handbook 2018 (foundational) | 10.3362/9781908176707 | 2.5-3 L drinking water and 2,100 kcal per person per day |

- **Danger checklist (more careful).** It no longer says "Leave now" at the first Danger reading.
  It now says: *Check official instructions every 15 minutes* (JPS Public Infobanjir, NADMA, MET
  Malaysia, police, district office; if they say leave, go at once), then *Leave if the river stays
  at Danger for 30 minutes* (two JPS readings in a row), sooner if officials say so, the water is
  rising fast or it reaches your road; households with an older person, a wheelchair user or no
  transport leave now (they were already told to leave at Warning). The Home checklist card says
  "Check official orders; leave if Danger lasts 30 minutes". No study gives an exact "minutes at
  Danger" rule; 30 minutes comes from these:

| Study | DOI | What it says |
|---|---|---|
| Zhang et al. 2024, Hydrology and Earth System Sciences 28, 5229-5247 | 10.5194/hess-28-5229-2024 | the farthest person needs about 25 min to reach the shelter, so an immediate-evacuation warning needs at least 30 min lead time; ready-to-evacuate 60 min |
| Wu et al. 2026, Proc. ISCRAM 23 (Beijing flash flood, 197 households) | 10.59297/88b3z432 | 42.6% left within 15 min but 20.8% waited over 2 hours; clearer, actionable warnings and readiness went with earlier departure |
| Mizumura & Taguchi 2025, City and Built Environment 3, 11 | 10.1007/s44213-025-00054-7 | once flooding starts, leaving by car near rivers becomes hard quickly; walking stays possible longer |

- **Danger + long rain = leave now.** At Danger the app reads the last 72 hours of the area's rain
  gauge (Supabase `jps_rainfall`, `LiveRainHistorySource`) and its rain outlook. If one of these
  spells happened (`detectRainSpell`) **and** more rain is forecast (`moreRainExpected`: a MET
  Malaysia warning, MET rain or at least 1 mm tomorrow, or at least 1 mm in the next 3 hours), a red
  card on Home and at the top of the Danger checklist says "Leave now, do not wait 30 minutes":
  - rain on each of the last 3 days: at least 1 mm in each 24-hour period;
  - heavy rain for half a day: at least 20 mm in the last 12 hours, rain in at least 9 of them;
  - steady rain for a day: at least 10 mm in the last 24 hours, rain in at least 18 of them.
  The amounts are the ETCCDI daily bands the app already uses (rain day 1 mm, heavy 10 mm, very heavy
  20 mm; docs/references.md). No 2023-2026 study gives day or hour cut-offs for leaving, so these
  are planning thresholds agreed with the project owner (30 Nov 2026). MET Malaysia's own
  continuous-rain warnings (Waspada / Buruk / Bahaya) count as "more rain". Offline or with no rain
  history (sample mode), the card does not show and the 30-minute rule stands. The Danger
  checklist text also says to leave now after these rain spells.
- **Hourly AI forecast workflow** (`.github/workflows/forecast.yml`, step 5 of
  docs/forecast-switch-plan.md): at :30 every hour it exports all readings since 17 Nov, retrains,
  forecasts from now, checks skill, signs, and uploads `forecast.json` + `.sig` to Supabase
  Storage. It needs the repository secrets `SUPABASE_URL`, `SUPABASE_SECRET_KEY`,
  `FORECAST_SIGNING_KEY` and `FORECAST_KEY_ID` (already set), and the app trusts key `fr-2026-1`
  (`trustedForecastKeys`, since commit 035ad8e). It also needs the public `forecasts` bucket
  (plan step 3). Until a run succeeds the app keeps the labelled practice forecast.

- ***We're coming* matches the household form.** The daily-medicine and oxygen / machine switches
  and the "medicine that needs a fridge" and wheelchair choices are gone (wheelchair users and pets
  have their own rows and are still sent to staff as needs). *What will you need?* now offers *Paracetamol (fever
  medicine)* next to baby formula, diapers and other (`SpecialNeed.paracetamol`, need code
  `paracetamol`). Paracetamol has a target of **one strip of 10 x 500 mg per family that ticked it**
  (`SupplyPer.family`, `HeadcountEntry.paracetamol`, `HeadcountRow.paracetamol`; the database view
  counts families with that need). Children need syrup by weight from the medical team. (A first
  version counted people with fever or flu; replaced the same day.)

- **Centres list wording.** "(straight line)" is gone. Before the road route is known a centre
  shows "x km · route not loaded yet"; over 150 km (`maxRouteKm`, the route server's limit) it
  shows "x km · too far" and the map draws no line, only the highlighted centre pin (Centres map,
  route page, Prepare "Your way out"). "Spaces taken" no longer says "(estimate)".

### Limits to know

- Rain history: a gauge hour with no reading counts as dry, so a gauge that drops out can miss a
  spell (the 30-minute rule still applies).
- The Danger "30 minutes" is the user's own count from the JPS readings; the app does not yet
  show how long a station has been at Danger.
- The dashboard does not save to Supabase yet; that needs staff sign-in and write access.
- Pads: people at a centre who did not register count as half needing pads (12 each).
- Babies, elderly and pad users come from families who registered.
- Family registration (`family.sql`) does not ask about pads yet; the database view counts half
  of its adults and elderly instead.
- First aid has a target only in the database (from reported sickness); in the app it is stock only.
- Sample centres (Johor) have no Selangor / Melaka district, so a centre added in sample mode skips
  the district rule (same name and capacity checks).

### Round 12 test plans

| Plan | File | What it checks |
|---|---|---|
| RA1 | flood_core relief_admin_test | password rule: the three test passwords pass; each missing part named |
| RA2 | flood_core relief_admin_test | admin1/2/3 sign in as Super Admin / Coordinator (Hulu Langat) / Field Officer; wrong password, blank, deactivated refused; Supabase sign-in request and errors |
| RA3 | flood_core relief_admin_test | every supply cites a listed study, pack sizes valid; needed vs stock for 3 days (rice, canned, oil, soft food, pads 24 per person who needs them / 12 per unregistered person); cook vs meal packs; expired stock and closed centres not counted; other areas refused |
| RA4 | flood_core relief_admin_test | received / given out never below zero; transfer joins a line and keeps the supply; field officer only at own store |
| RA5 | flood_core relief_admin_test | centre with room for a family skips full, closed and too-small centres |
| RA6 | flood_core relief_admin_test | age groups must add up (household profile, headcount); pads at most adults + 60+ and come down with them; staff summary sums them |
| TP108 / SD1-SD4 | app staff_dashboard_test | 4 taps do nothing, 5 open; counts match the public list; tiles open details; arrivals, finding space, closing shows on the public side; needs in packs, food plan; add stock: name follows type and size, hold to count faster, name optional; pads in pads |
| TP47, TP56, TP78, TP79 | app ui_test, round7_ui_test | Save / Send wait until the age groups add up (amber reminder); pads row stops at adults + 60+; values saved and sent |
| RS1-RS3 | flood_core rain_spell_test | the three rain spells and their edges; more rain expected (warning, next 3 h, tomorrow, MET class) or not; jps_rainfall query and one value per clock hour |
| TP109 | app danger_rain_test | Danger + heavy rain for half a day + rain forecast: Leave now card on Home and Prepare; dry forecast or little rain: no card |
| SH6b | supabase/test/shelter_triage_test | relief_supplies.sql: old kinds renamed or refused, expired stock skipped, pads, meal packs vs rice plan, soft food, diapers, first aid; pad users kept, refused beyond adults + elderly; age groups that do not add up refused; no groups (older app) still accepted |

## Free-plan check for the next 8 months (30 Nov 2026)

Checked so the project stays free until about Aug 2027.

| Platform | Free limit | Use now (and in 8 months) | Status |
|---|---|---|---|
| GitHub Actions | unlimited minutes for a public repo (`scenery9/flood-system` is public) | JPS logger every 15 min, forecast hourly, weather 4 a day, archive daily | OK while the repo stays public |
| GitHub repo size | about 1 GB recommended | ~4 MB now; archive ~145 KB a day plus weather ~25 KB a day = about 45 MB more by Aug 2027 | OK |
| GitHub scheduled runs | turned off after 60 days with no repo activity | the daily archive commit keeps the repo active | OK |
| Supabase database | 500 MB | logger keeps 30 days, about 150 MB | OK |
| Supabase data out (egress) | 5 GB a month | forecast workflow now downloads only the days not yet in `data/` (`export.database_since`), about 1-3 MB a run, at most about 2 GB a month; before this fix it re-downloaded every day since 17 Nov (20-50 GB a month) | OK after the fix |
| Supabase Storage | 1 GB stored, cached data out 5 GB a month | `forecast.json` written without spaces: 460 KB (35 KB gzipped, was 874 KB); each phone downloads it at most every 15 minutes while open | OK for a class-size group of users |
| Supabase Edge Functions | 500,000 calls a month | send-alerts every 15 min (~2,900 a month) plus routes | OK |
| Supabase pausing | after 7 days with no activity | the logger writes every 15 min | OK |
| openrouteservice | 2,000 routes a day | routes are saved on the phone and refreshed at most every 30 min | OK for a demo |
| Open-Meteo | 10,000 calls a day (non-commercial) | weather job 4 times a day | OK |
| Firebase Cloud Messaging | free | push alerts | OK |
| JKR logger | runs on the owner's laptop | twice a day (12:30, 21:30); no catch-up at startup | changed from hourly |


## Ongoing floods from JKR (30 Nov 2026)

Floods JKR reports on bencana.jkr.gov.my are now shown in the app, with whether each is still going on.

- **Settled rule** (owner's choice): settled at the earliest of (1) JKR marks every report "Completed",
  (2) JKR took the notice down, (3) 8 days after the JPS rivers within 15 km fell back from
  Warning/Danger to Alert or lower. The clock restarts if a river rises to Warning again within the 8
  days; a rise after 8 quiet days is a new flood and does not reopen the old one. With no river
  station nearby, the 8 days count from the report. Evidence: docs/references.md 29-31 (Campo et al.
  2026, doi:10.1029/2025RG000885; Munasinghe et al. 2023, doi:10.1038/s43247-023-01129-1; Tull &
  Passalacqua 2025, doi:10.1029/2024WR038582). No study gives the "river normal for N days" figure
  directly; 8 days is the median flood length.
- **Taken down by JKR:** the portal lists only current incidents. The logger now writes one `jkr_run`
  row, last, for each run that read the whole list. An incident missing from a later run counts as
  taken down; a failed run or a laptop that was off leaves no row, so it never looks like a removal.
- **Database:** `supabase/flood_status.sql` (run after `flood_events.sql`): table `jkr_run`, view
  `jkr_flood_event` (status, settled_at, settled_reason, rivers_fell_at, and each nearby river's
  lines, highest level during the flood and latest level as JSON). River readings come from
  `jps_river_levels` (30 days kept) and the levels saved with each JKR sighting.
- **Shared code:** `flood_core/lib/src/services/flood_events.dart` (FloodEvent, LiveFloodEventSource,
  SampleFloodEventSource for builds without Supabase).
- **App:** Home's *My areas* tile is replaced by *Ongoing floods* (My areas stays in More and on the
  area cards). The screen shows Ongoing and Settled as two separate lists (switch at the top); a flood
  opens with its status, *Settles by* date, road status and the rivers nearby.
- **Limits:** the JKR logger runs on the owner's laptop twice a day, so a removed notice shows up to
  about 9-15 hours late, and not while the laptop is off (the 8-day rule still settles it). If JPS
  readings stop, the 8-day clock cannot see a high river and may settle a flood early.
- **Free limits:** about 10 incidents and 2 runs a day; the app reads up to 100 rows when the screen
  opens. Negligible.
- **Tests:** supabase/test/flood_status_test.mjs (14), flood_core flood_events_test (FE1-FE3),
  logger test_collect_records_the_run_last, app flood_events_test (TP110), round7_ui_test grid ids.
- **To do on Supabase:** run `supabase/flood_status.sql` once.

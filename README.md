# FloodReady: explainable AI flood early-warning app

FloodReady is a mobile app that helps households in **Selangor and
Melaka, Malaysia** follow river levels near them, get flood alerts, prepare, and find a relief
centre. It also predicts the river level 3 hours ahead with an AI model and **explains each
forecast in plain words** (for example, "42 mm of rain in the last 3 hours raises the forecast").

> **Not an official warning service.** FloodReady uses public JPS (Department of Irrigation and
> Drainage) readings and a student-built model. Always follow JPS, NADMA and local authorities.

**Where to start**

| I want to | Go to |
|---|---|
| Try the app with made-up data | [Install and run](#install-and-run), sample mode |
| Run the app with real river data | [Install and run](#install-and-run), live mode |
| Create a login for relief centre staff | [Create a staff login](#step-9-create-a-staff-login) |
| Set up my own database and alerts | [Backend setup](#backend-setup-live-mode) |
| Fix a problem | [If something goes wrong](#if-something-goes-wrong) |
| Learn how the forecast works | [AI prediction logic](#ai-prediction-logic) |

Contents: [What the app does](#what-the-app-does) ·
[How it works](#how-it-works) · [AI prediction logic](#ai-prediction-logic) ·
[Tech stack](#tech-stack) · [Repository layout](#repository-layout) ·
[Install and run](#install-and-run) · [Backend setup](#backend-setup-live-mode) ·
[Tests](#tests) · [Limitations](#limitations) · [More documents](#more-documents)

---

## What the app does

The app has four tabs and runs in **English, Bahasa Melayu and Chinese**.

### Home
- **Saved areas** (up to 5): a swipeable card per area. Each card shows the river's risk level
  (**Normal / Waspada (Alert) / Amaran (Warning) / Bahaya (Danger)**), the level in metres, the
  next threshold, and how old the reading is. Under that is the **rain band** (No rain / Light /
  Moderate / Heavy / Very heavy, with mm/h). It comes from the station's own gauge or, if it
  has none reporting, the nearest gauge within 10 km, named with its distance. A saved rain
  gauge with no river sensor leads with the rain band ("Heavy rain") instead.
- With no saved areas, the card shows the **river station nearest you**, with a Save button.
- The **AI forecast card** ("Next 3 hours") shows the expected level, a likely range, a gauge
  and a read-aloud button. *Why does the AI say this?* lists the readings that pushed the
  forecast up or down the most. A help icon beside the list title explains it in a pop-up.
  Tapping a reading opens a page that says why it matters, charts that station's last 3 hours
  (upstream readings show each upstream station), and lists the levels it is judged against.
  River stations use their JPS Alert, Warning and Danger heights. Rain gauges use the MET Malaysia
  rain classes (Light, Moderate, Heavy, Very heavy), because JPS sets no levels for rain.
- A **High-risk stations** list and an alert banner.
- A **location icon** beside the title, and in the corner of the Centres map. It opens a pop-up that
  says which location is in use ("Using your phone's location, near Puchong") with a **Change location**
  button to pick a place on the map instead of GPS, or to switch back. A chosen place is used for the forecast,
  nearby stations, alerts and the start of routes. Headcounts, family check-ins and SOS texts only send
  the phone's real position. With no GPS (refused, off, or failed), the app uses Android's approximate
  location or the last known position, then the first saved area in Home's order, then a fixed point.
- A shortcut grid: Relief centres, Alerts, **Ongoing floods**, Household, Emergency numbers and **Weather**
  (My areas stays in More and on Home's area cards).
- **Ongoing floods:** floods JKR reported on roads, ongoing and settled shown apart, each with the
  nearby rivers' highest and current level. Settled when JKR marks it completed or takes the notice
  down, or 8 days after the nearby rivers fall back to Alert or lower (docs/references.md, 29-31).
  News headlines from the last 3 days are listed below, marked as not confirmed.
  The page shows when the JKR list was last checked, and warns when that is over 24 hours ago or never.
  *Weather* shows MET Malaysia's latest rain radar picture. It opens on the user's side of
  Malaysia (Peninsular or Sabah & Sarawak, or all of Malaysia when the real location is unknown),
  can be switched between the three, and pinched to zoom. *Next 3 hours* plays MET's nowcast: the
  radar now, then MET's forecast of where the rain moves over the next ~3 hours (24 pictures, about
  8 MB). Both open zoomed in to fill the phone's tall screen, centred on the user's location
  (pinch out for the whole picture). MET's newest pictures are fetched each time the page opens or
  Refresh is tapped; they do not update by themselves while the page stays open (the time on each
  picture shows its age). Both are for people to look at only; the AI forecast does not use them.

### Prepare
- A household profile (people by age group, older adults, wheelchair, pets, transport).
  It does not ask about medicine or oxygen; every go-bag list includes them instead. It can be locked behind the phone's
  fingerprint, face or PIN.
- A checklist that changes with the current risk level, a go-bag list matched to the
  household, and safety cards with one-tap *Call 999*.

### Centres
- A map (OpenStreetMap) with river and rain layers and relief centres.
- Station lists sorted *Near me* or *Highest risk*, with 5 / 10 / 30 km filters.
- Relief centres with capacity, opening status and drive time.
- An **in-app route guide** that works offline once saved: one step at a time, read aloud,
  with warnings for flooded river stations near the route.
- *Tell this centre we're coming*: a headcount with people, needs and pets, then
  *On the way / Arrived / Left*.

### More
- *Alerts near you now* covers saved areas, the nearest station and stations within 10 km.
  It also lists what the AI expects to reach Warning or Danger within 3 hours.
  Each row shows the level as a colour icon (a key for Danger, Warning, Alert and Normal sits above
  the list). Press and hold a row to move it, or swipe it left to remove it after a confirm pop-up.
  A removed alert stays off the list until the river reaches a higher level, and phone notifications
  do not change. The page shows the top 5, with *View all* for the rest.
- **Push notifications**, which arrive even when the app is closed. You choose the
  *Notify me from* level, and can set a river-height alert for any station using its own JPS
  Alert / Warning / Danger heights.
- Saved areas (add by State, then District), language, text size, high contrast, read aloud,
  emergency contact, *Choose a place on the map*, and pages on how the AI works.

### Staff side (relief centre admin)
- Roles: Super Admin, Coordinator (one district), Field Officer (one resource point).
- Each role has its own access to relief centres, stock and headcounts.
- The rules are enforced in `flood_core` **and** by Supabase row-level security, so a modified
  app cannot get round them.
- **Relief centre admin dashboard:** More → tap *Relief centre staff* 5 times, then sign in.
  - Changes are saved to Supabase and reach open apps by themselves, usually within about a second
    (Supabase Realtime, `supabase/live_updates.sql`). The signal holds no details, so each app loads
    the centres again. The 15-minute refresh stays as a backup.
  - If two staff change the same number at once, the app reads it again instead of overwriting it.
  - The session is kept in memory only, so closing the app signs staff out.
  - Staff pages lock after 15 minutes without use, and open again with the phone's fingerprint or PIN.
  - Every staff change is recorded in `staff_changes`, which only a Super Admin can read.
  - In sample mode there is no sign-in, and changes show on the same phone only.
  - The public never sees supplies.
  - *Overview*: four tiles that open their details (open centres, people sheltered per centre,
    full centres, short supplies) and a *Needs attention* list grouped into hall capacity,
    supplies short, stock expiring and families with special needs.
  - *Centres*: filter All / Open / Full / Closed; add, open/close, arrivals and departures,
    *Edit capacity*, and a map pin set while adding a centre (move the map under the pin) that can be moved later
    (Super Admin and Coordinator only; pins of centres from `places/centres.csv` are changed in that file), families coming (babies, elderly, sanitary pads, wheelchair), find a centre with space for a
    family, delete an empty centre.
  - *Supplies*: needed vs in stock for 1, 3 or 7 days, *Cook at centre* or *Meal packs*, needs
    shown in packs (bags, bottles), received / given out, move stock to another store. *Add stock*
    has a size menu (rice 10 kg / 5 kg bag, water 1.5 L / 500 ml / 5 L) and − / + buttons (hold to
    count faster); the item name fills itself from the type and size and is optional.
  - Stores and stock are practice data in sample mode only.
- **Supply list** (`flood_core` `ReliefSupplies`, database `supabase/relief_supplies.sql`): water,
  food, bedding, hygiene, baby, health, clothing and mobility items, each linked to a 2023-2026
  flood or shelter study with its DOI (listed in the app under *Studies behind the supply list*).
  Targets: drinking water 3 L per person per day (1.5 L, 500 ml or 5 L bottles); food either as cooked meal
  packs (3 per person per day) or cooked at the centre: rice 350 g (a 10 kg bag feeds about 28
  people a day, a 5 kg bag about 14), 1 can of fish or meat, at most 1 pack of instant noodles,
  25 ml cooking oil and 20 g sugar per person per day; biscuits 1 pack per person per day; soft
  food: rice porridge or instant oats 2 packs and milk powder or a high-protein drink 1 sachet per
  person aged 60+ per day, infant cereal or mashed porridge 2 sachets per baby (6 months to 3 years)
  per day; 1 blanket, 1 mattress and 1 toiletries kit per person; **sanitary pads 24 (one pack) per
  person who needs them (asked per household, at most its adults and 60+), and 12 (half a pack)
  for each person at the centre who did not register**; diapers 6
  per baby per day; 1 wheelchair per person who needs one. Pads, diapers and soft-food amounts are planning figures.
- **Who are they?** (household form and *We're coming*): babies, children, adults and 60+ must add
  up to the people living there or coming (Save / Send wait until they do), and one more row asks
  how many need sanitary pads (at most the adults and 60+). Staff use it for the pad count.
  *We're coming* matches the household form (no oxygen or daily-medicine questions); under *What
  will you need?* a family can tick *Paracetamol*, and staff plan one strip of 10 per such family.
- **Danger advice:** check official instructions every 15 minutes; leave if the river stays at
  Danger for 30 minutes, or **now** when the area's rain gauge saw a long rain spell (3 rainy days,
  heavy rain for half a day, or steady rain for a day) and more rain is forecast.
- **Staff sign-in** (`LiveStaff`, `StaffLoginService`): username +
  password through Supabase Auth, then the staff profile decides role and area. Passwords need
  8+ characters with a capital letter, a small letter, a number and a symbol.
  The steps to make one are in [Create a staff login](#step-9-create-a-staff-login).

---

## How it works

```
 JPS Selangor API ──┐                      ┌─► data/YYYY/MM/*.csv.gz   (daily archive in this repo)
 JPS Melaka pages ──┼─► logger (GitHub     │
 publicinfobanjir ──┘   Actions, every ────┼─► Supabase Postgres  ◄──── app (live stations, centres,
 (both states,          15 min) ◄──────────┼──── pg_cron starts it      reports, headcount)
  second source)                           │     jps_latest view
                                           │     pg_cron, every 15 min
                                           │       └─► Edge Function send-alerts ─► Firebase ─► phone
                                           │     Edge Function route ─► openrouteservice (key stays server-side)
                                           │
 ml/ (Python, XGBoost + SHAP) ◄── export ──┘──► forecast.json ─► Supabase Storage ─► app's AI forecast card
                                                 (publishing job: see "AI prediction logic")
```

- **Data logger (`logger/`).** Every 15 minutes a GitHub Actions job reads every JPS river-level
  and rainfall station in Selangor (about 330) and Melaka, and stores new readings in Supabase.
  JPS only shows each station's latest value, so this log is what builds the history the
  model needs. A daily job moves finished days into compressed CSV files in `data/`, so
  Supabase keeps only the last 14 days (3 days of hourly rain forecasts) and stays within the free plan.
  - **Kelantan, Terengganu, Pahang and Johor** are logged for model training only and never reach the app. Each run
    keeps its readings as a GitHub file for 5 days, and the nightly job merges them into `data/training/`
    (`logger/jps_logger/run_files.py`). While `TRAINING_IN_SUPABASE` in `archive.py` is `True`, a second copy goes to Supabase.
  - **Two sources per state.** Selangor is read from the Selangor API first; if it fails, finds
    nothing, or a district fails, the national pages (publicinfobanjir.water.gov.my) fill in.
    Melaka is read from the JPS Melaka pages first, and publicinfobanjir is always read too:
    it lists about 23 Melaka stations the Melaka pages do not. The order is `SOURCES` (and
    `ALWAYS_BOTH`) in `logger/jps_logger/collect.py`. publicinfobanjir has no map positions, so
    stored positions are kept; Selangor stations are matched by their national id
    (`jps_stations.jps_wl_id`, `jps_rf_id`), which every normal run saves, and 4 Melaka
    stations with a different code there by `MELAKA_CODES`.
  - **Started by Supabase.** GitHub's own schedule is best-effort and at times ran the job
    only every 5–8 hours, so the app showed "No recent data". Supabase `pg_cron` now starts
    the workflow every 15 minutes (`supabase/logger_schedule.sql`); GitHub's schedule stays
    as a backup.
- **Risk level.** Each river station has JPS thresholds (normal, alert, warning, danger). The
  level is taken from the latest reading against those thresholds. A reading older than
  **3 hours** is *stale*: it is shown but never raises a warning. Sensor fault codes
  (-9999 / -8888) count as no data.
- **Rain bands** (1-hour rolling total from JPS): no rain 0 mm; light ≤ 10; moderate ≤ 30;
  heavy ≤ 60; very heavy > 60 mm/h. These cut-offs are provisional and still to be confirmed
  against MetMalaysia. Measured rain does not change the river risk level.
- **Rain forecast, 3 days ahead** (`logger/jps_logger/weather.py`, every 6 hours): Open-Meteo
  (mm and the share of 8 weather models expecting rain) and MET Malaysia (official forecast text
  per district, and warnings), stored in `weather_outlook` (`supabase/weather.sql`) and archived
  in `data/forecast/`. The river risk level stays as measured; a separate **outlook** is one
  level higher when very heavy rain (>= 20 mm/day, ETCCDI R20mm) is forecast with >= 70% of
  models agreeing AND MET Malaysia also expects rain or has a warning out (or a MET Buruk/Bahaya
  warning is in force), while the river is at Alert or within 80% of it
  (`packages/flood_core/lib/src/risk/joint_risk.dart`). Each reason names its source
  ([docs/references.md](docs/references.md)). How the forecast model works, in plain terms:
  [docs/how-the-model-works.md](docs/how-the-model-works.md). What the real logs show:
  [docs/rain-forecast-evidence.md](docs/rain-forecast-evidence.md). Plan to the W10 performance
  analysis and panel demo: [docs/roadmap.md](docs/roadmap.md); progress by day:
  [docs/daily-updates.md](docs/daily-updates.md).
- **News reports of floods** (`logger/jps_logger/news.py`). Place names are from OpenStreetMap contributors (ODbL).
  - `--live`, every 3 hours (`log_floods.yml`): sends new Selangor and Melaka headlines to `news_reports`
    (`supabase/flood_news.sql`). The app lists them on *Ongoing floods* as not confirmed. They never change the
    flood chance or send an alert.
  - `--since DATE --until DATE`, by hand: finds news near a river that reached Danger and saves the links in
    `data/incidents/news/`. A person confirms each match. Add `--training` for the four training states.
- **Open relief centres from JKM** (`logger/jps_logger/jkm_floods.py`, every 3 hours): saved in `data/incidents/jkm/`
  as evidence of real floods in six states.
- **Flood labels** (`python -m jps_logger.flood_labels`): marks each high river as `flood` or `unknown`, and quiet days
  as `no_flood`, in `data/training/flood_labels.csv`. For a later training test only.
- **Reported incidents from JKR** (`logger/jps_logger/jkr.py`, twice a day on a PC in Malaysia, `logger/run_jkr_local.ps1`): the
  current floods, landslides and road collapses on JKR's public portal (bencana.jkr.gov.my),
  with position, district, status (e.g. "Water Rising"), road status and flood depth, plus the
  3 nearest JPS river stations and rain gauges within 15 km and what they read at that moment
  (`supabase/jkr.sql`, archived in `data/incidents/`). The officer's name and phone numbers in
  the portal's records are never stored. When JKR types a position outside Malaysia, the logger puts the
  decimal point back only if a nearby station agrees, else the flood is saved without a position.
  The 6-hourly rain forecast also covers each current
  incident location (ids `JKR-<id>`), so the areas being reported get their own forecast.
- **Push alerts.** The phone signs in to Supabase anonymously (no account) and registers its
  Firebase token and its rules. Every 15 minutes Supabase's `pg_cron` calls the `send-alerts`
  Edge Function. A notification is sent:
  - when a rule first becomes true;
  - when the river moves up a level;
  - every 45 minutes while at Danger.

  Stale readings change nothing.
- **Routing.** The app calls our own `route` Edge Function, which holds the openrouteservice
  key and applies per-phone and overall rate limits. The last 3 routes are kept on the phone.
- **Offline.** The last centres list and saved routes are kept on the phone. Data reloads every
  15 minutes while the app is open.
- **Two modes.** With `app/secrets.json` (Supabase URL + publishable key) the app runs in **live
  mode** on real JPS data. Without it, it runs in **sample mode** on made-up Johor/Selangor
  stations, so every screen can be demonstrated offline.

---

## AI prediction logic

### Model (Python, `ml/flood_ml/`)

**Goal.** For each river station, predict the **change in river level over the next 3 hours**
(`target_change_m = level(t+3h) − level(t)`). The app then adds that change to the current
level and turns the result into Normal / Waspada / Amaran / Bahaya using the station's
thresholds.

1. **Cleaning (`features.py`).**
   - Fault codes and negative rain are removed.
   - **Levels below 0 are kept.** They are real: about 25 tide gates (*pintu air*, *kunci
     air*) and river mouths read below 0 at low tide, and 8 stations have a JPS normal
     level below 0 (e.g. Barrage Sungai Melaka D/S, -2.0 m).
   - **A 0.00 m glitch is removed.** The feed sometimes sends exactly 0.00 for a moment,
     e.g. 42.86 → 0.00 → 42.86, often at many stations at once (11 stations on 19 Nov 2026
     at 22:30 UTC). A 0.00 is removed when:
     - the nearest readings within 2 h on each side are more than 0.3 m away; or
     - the readings within 30 min on both sides are on the same side of 0 and at least
       0.1 m from it (0.21 → 0.00 → 0.20).

     A 0.00 the tide passes through (0.08 → 0.00 → -0.08) is kept. On the 17–23 Nov
     archive, 34 of 77 zero readings were removed. The logger also skips such a 0.00 as it
     arrives, when the station's previous reading is under 2 h old and more than 0.3 m
     away, so the app never shows a false "0.00 m".
   - **An isolated spike is removed from the training copy** (`drop_spikes`). A reading that
     jumps ≥ 0.5 m away and straight back within 30 min, while the readings either side
     agree (32.77 → 15.97 → 32.74), is left out. Spikes of 0.3–0.5 m are kept and counted as
     suspect. A jump that stays (heavy rain, tide, gate) is always kept. The raw readings are
     never changed. Counts are in `metrics.json` → `cleaning`; reasons and numbers in
     [docs/dev-roadmap.md](docs/dev-roadmap.md).
   - Readings are resampled to **hourly**: rain is summed, and the last level in each hour
     is kept.
   - River-level gaps of up to **2 hours** inside the series are filled by straight-line
     interpolation. Longer gaps stay missing.
2. **Features: 14 inputs per hour.**

   | Group | Inputs |
   |---|---|
   | This station (10) | `level_above_normal`, `level_change_1h`, `level_change_2h`, `level_change_3h`, `same_time_12h_ago`, `same_time_25h_ago`, `rain_sum_1h`, `rain_sum_3h`, `rain_sum_6h`, `rain_sum_24h` |
   | Upstream stations (4, averaged) | `up_level_change_1h`, `up_level_change_3h`, `up_rain_sum_3h`, `up_rain_sum_6h` (left empty when a station has no upstream stations) |

   **What the river did one cycle ago.** `same_time_12h_ago` is the change over the 3 hours
   that followed the same moment 12 hours earlier, about one tide (12.42 h).
   `same_time_25h_ago` is the same 25 hours earlier, about one lunar day (24.84 h).
   - Taman Sri Muda is tidal: it rises and falls about twice a day, by a median of 1.6 m a day.
   - Each station's own history carries its tide timing, so no tide table is needed.
   - Inland stations simply learn that these inputs matter less.
   - On the Selangor readings of 20–23 Nov 2026, adding these two inputs gave:

     | | Before | After |
     |---|---|---|
     | MAE | 0.209 m | 0.124 m |
     | Recall (Alert or above) | 0.29 | 0.65 |
     | F1 | 0.36 | 0.76 |
     | Taman Sri Muda MAE | 0.345 m | 0.111 m |

   - Clock-based tide waves (sin and cos of the time over 12.42 h and 24 h) added little,
     so they are not used.

   Upstream links come from the stations file. The Klang target is Taman Sri Muda
   (`BKLG0002L`), with Puchong Drop (`BPTL0004L`) and USJ 1 (`BPTL0061L`) upstream
   (`ml/stations_klang.json`).

   **Training on many stations (`ml/stations_training.json`).** Three stations give few rows
   and, until the river floods, no Alert-level hours at all. The inputs are all relative to
   each station (level above its own normal, changes, rain), so one model can learn from
   every sound river station in **Selangor and Melaka**, and every station gets a forecast.
   The file holds the three Klang stations unchanged (with their upstream links), then about
   120 Selangor and 20 Melaka stations. Thresholds are read from the same JPS sites as the
   logger: the Selangor feed, and the Melaka site plus publicinfobanjir, under the codes
   the logger stores readings with. Each station has a `state`, and `metrics.json` reports
   the main results per state (`by_state`), so a good overall score cannot hide a state the
   model does badly in. It is made with
   `python -m jps_logger.stations_file --base ../ml/stations_klang.json --data ../data --out ../ml/stations_training.json`
   (run in `logger/`). A station is left out when:
   - a threshold is missing or 0, or the thresholds are out of order;
   - it has under 300 logged readings;
   - its level never moves (a stuck sensor);
   - its usual level is already at or above Alert.

   Export with `--stations ../ml/stations_training.json` and train with
   `--stations stations_training.json`.

   First run on both states (17–23 Nov 2026 archive):

   | | Stations | Test rows | MAE (no change) | Alert-or-above hours | F1 |
   |---|---|---|---|---|---|
   | Selangor | 123 | 2,538 | 0.122 m (0.248 m) | 52 | 0.76 |
   | Melaka | 20 | 420 | 0.185 m (0.301 m) | 13 | 0.56 |

   A Melaka-only model did no better on Melaka (MAE 0.184 m), so one shared model is used.
3. **Training (`train.py`, `ensemble.py`).**
   - A **weighted tree ensemble** of XGBoost, LightGBM, CatBoost and a random forest
     (XGBoost's random-forest mode), all predicting the 3-hour change.
   - Weights are 1 / MAE on a validation slice at the end of the training period, and sum to 1.
     The models are then retrained on all training rows.
   - The ensemble's TreeSHAP values are the same weighted average of each model's TreeSHAP
     values, so they still add up exactly to the forecast.
   - The split is **by time**: the oldest 80% of hours train the model and the newest 20% test
     it, with a 3-hour gap so no future value leaks into training. There is no random split.
   - Training needs at least 200 training rows and 50 test rows.
4. **Evaluation.**
   - The model is compared with two baselines:
     - "no change" (the river stays where it is);
     - the straight-line trend used by the existing FloodWatch app (a line through the last
       4 hourly levels, extended 3 hours).
   - Reported measures are **prediction metrics only** (`ml/flood_ml/metrics.py`; the forecast
     is a water level, not a yes/no answer): MAE, RMSE, Nash-Sutcliffe efficiency (NSE),
     Willmott's index of agreement (d), persistence index (PI: 0 = no better than "no change"),
     bias and peak error. They are given overall, on high-water hours, and per state.
     NSE and d are worked out within each station, because river levels use local datums.
     Sources: `docs/literature.md`. Accuracy, precision, recall, F1, AUC and confusion
     matrices were removed in Nov 2026 at the supervisor's request (older tables below
     still show them).
   - **Model comparison (`compare.py`).** 16 methods on the same inputs, split and metrics:
     no change, the FloodWatch line, ridge regression, SVR, k-nearest neighbours, random
     forest, extra trees, histogram gradient boosting, MLP, LSTM and GRU (only when PyTorch
     is installed), each ensemble member on its own, and the weighted ensemble. Run `python -m flood_ml.compare --practice` (or
     `--stations stations_klang.json --readings readings.csv`); it prints a table and writes
     `ml/output/comparison.json`.
5. **Likely range (`band_m`).** The error that 80% of test forecasts stayed within. The app
   shows *likely between* `predicted ± band_m`.
6. **Explanation (`predict.py`).** Exact **TreeSHAP** (each member's built-in TreeSHAP, averaged
   with the ensemble weights) splits each prediction into one contribution per input, in
   metres, plus a base value. These add
   up exactly to the predicted change, so every reason shown is part of the real calculation,
   not a separate guess.
7. **Output (`run.py`).** Writes `forecast.json` (schema 1): per station, the current level,
   the predicted level, low and high, and the factors with their `impact_m`. It also writes
   `metrics.json` and `model.json`.

### In the app (Dart, `packages/flood_core`)

- **The file is refused** if:
  - the schema is wrong, the horizon is outside 1–24 h, a number is not finite, or the range
    does not contain the prediction;
  - it is over 3 hours old or dated in the future;
  - its signature is missing or wrong.
- **A station's forecast is refused** if:
  - it is based on readings over 3 hours old;
  - it is absurd: a change over 5 m, or a level far outside the station's thresholds.
- **Trend.** Rising or falling if the change is at least 5 cm, otherwise steady.
  - *Predicted risk* uses the most likely level.
  - *Worst case* uses the top of the range ("If it reaches the top of the range: Amaran").
- **Reasons.** The three inputs with the largest effect (at least 1 cm) are shown as sentences
  in English, Malay or Chinese, such as "River rose 0.12 m in the last 3 hours (raises the
  forecast)".

### Current status: the real model is live

JPS logging started on **17 Nov 2026**. The hourly GitHub job *Publish AI forecast* now trains the model,
signs the forecast file and uploads it to Supabase Storage (`forecasts/forecast.json`).

- **Live mode.** The app uses the real forecast when its signature is valid and it is under 3 hours old.
  If not, the forecast card shows a **practice forecast**, which is a simple rule worked out in the app. It
  is marked *Practice forecast · Not real predictions yet*, and it never makes alerts or list arrows.
- **Sample mode.** The made-up stations use a sample `forecast.json`.
- **Quality check.** A state's forecast is published only when the model beats "no change" there.
- **Going back.** The checks and the steps to return to the practice forecast are in
  [docs/forecast-switch-plan.md](docs/forecast-switch-plan.md).

Run the model yourself on generated practice data (the numbers are **not results**):

```powershell
cd ml
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
python -m flood_ml.run --practice            # writes ml/output/{model,metrics,forecast}.json
```

On real JPS readings (archive in `data/` plus, with the Supabase variables set, the last 30
days from the database):

```powershell
cd logger
python -m jps_logger.export --since 2026-11-17 --stations ..\ml\stations_training.json --out ..\ml\readings.csv
cd ..\ml
python -m flood_ml.run --stations stations_training.json --readings readings.csv --weather ..\data\forecast
```

Retraining, then running the debug app on live data, step by step:
[docs/dev-roadmap.md](docs/dev-roadmap.md#how-to-retrain-and-run-the-app-on-real-jps-data).

---

## Tech stack

| Layer | Technology |
|---|---|
| Mobile app | **Flutter** (Dart 3, Material), Android first. Web and Windows run as previews. |
| App logic | `packages/flood_core`: pure Dart (models, risk rules, services), fully unit-tested |
| Maps and location | `flutter_map` + OpenStreetMap tiles, `latlong2`, `geolocator` |
| Phone features | `local_auth` (fingerprint/PIN lock), `flutter_tts` (read aloud), `url_launcher` (999, SMS, WhatsApp, Google Maps), `shared_preferences`, `flutter_native_contact_picker` |
| Push | Firebase Cloud Messaging (`firebase_core`, `firebase_messaging`), free plan |
| Backend | **Supabase**: Postgres with row-level security, anonymous auth, Storage, `pg_cron`, Edge Functions (TypeScript/Deno: `route`, `send-alerts`) |
| Routing | openrouteservice (HeiGIT), called only from the Edge Function |
| AI / ML | Python 3.13, pandas, numpy, **XGBoost, LightGBM, CatBoost** (weighted ensemble), TreeSHAP (built into each), scikit-learn (comparison) |
| Data logger | Python, `requests`, pandas, run by GitHub Actions, started every 15 min by Supabase `pg_cron` |
| CI | GitHub Actions: Dart, Flutter, Supabase SQL, Edge Function, ML and logger tests on every push |
| Data source | JPS Selangor public API, JPS Melaka public pages, national JPS pages (publicinfobanjir.water.gov.my); each state has a first and a second source |
| Weather | Open-Meteo and MET Malaysia (api.data.gov.my) rain forecast for the model; MET Malaysia rain radar pictures (`www.met.gov.my/data/radar_*.gif`) and 3-hour nowcast (`swirl-latest.gif`) shown in the app's Weather page |

---

## Repository layout

```
app/                  Flutter app (screens in lib/screens, wiring in lib/main.dart)
packages/flood_core/  Pure-Dart logic shared by the app: models, risk, forecast, alerts, services
ml/                   Python forecasting pipeline (flood_ml) + stations files + tests
logger/               Python JPS logger, daily archive, export to CSV for the model
supabase/             SQL (tables, RLS, views, cron), Edge Functions, database tests
places/               Relief centres and resource points (CSV), uploaded to Supabase by CI
data/                 Daily archive of logged readings (*.csv.gz), written by CI
docs/                 Staff login guide, development log, UI test plan, forecast switch plan
.github/workflows/    log_jps, log_weather, log_jkr, log_floods, archive_jps, places, test
```

---

## Install and run

Follow these steps on a Windows computer. If you only want to look at the app, use sample mode,
because it needs no accounts or keys.

### Step 1. Install the programs

| Program | Where to get it | Needed for |
|---|---|---|
| **Git** | https://git-scm.com/downloads | Downloading the project |
| **Flutter 3.50 (stable) or newer** | https://docs.flutter.dev/get-started | Building the app. It includes Dart. |
| **Android Studio** | https://developer.android.com/studio | Android tools and the phone emulator |
| **VS Code** (optional) | https://code.visualstudio.com | Editing and running with one key |
| **Node.js 22.18 or newer** (optional) | https://nodejs.org | Backend setup and database tests |
| **Python 3.13** (optional) | https://www.python.org/downloads | The data logger and the AI model |

1. Install Flutter in a short folder with no spaces, such as `C:\dev\flutter`.
2. Open Android Studio once and let it finish its first setup.
3. On the Android Studio welcome screen, click **More Actions > SDK Manager**, then the **SDK Tools**
   tab. Tick **Android SDK Command-line Tools (latest)** and click **Apply**.
4. Open **PowerShell** from the Start menu and run these two commands. Type `y` to accept each licence.

   ```powershell
   flutter doctor --android-licenses
   flutter doctor
   ```

5. Fix anything that has a red cross. You can ignore the Visual Studio line unless you want the
   Windows preview.

### Step 2. Download the project

Choose a folder **outside OneDrive**, because OneDrive can lock files during a build. In PowerShell, run
these commands. If you have no `D:` drive, use another folder such as `C:\dev`.

```powershell
mkdir D:\dev
cd D:\dev
git clone https://github.com/scenery9/fyp-flood-system.git
cd fyp-flood-system\app
flutter pub get
```

### Step 3. Choose sample mode or live mode

| Mode | What you need | What you see |
|---|---|---|
| **Sample** | Nothing | Made-up stations, relief centres and forecast. It works offline. Push alerts and routes in the app are off. |
| **Live** | The file `app/secrets.json` | Real JPS stations, real relief centres, push alerts, routes and the AI forecast |

For sample mode, go to Step 4.

For live mode, you need two values from Supabase.

1. Go to https://supabase.com/dashboard and open your project. If you have no project yet, do the
   [Backend setup](#backend-setup-live-mode) first.
2. Click **Connect** at the top of the page and copy the **Project URL**.
3. In the left menu, click **Project Settings > API Keys**. Copy the **Publishable key**, which starts
   with `sb_publishable_`. Do not use the secret key here.
4. In the `app` folder, create a file named `secrets.json`. Paste this in and put in your two values.

   ```json
   {
     "SUPABASE_URL": "https://YOUR-PROJECT-REF.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_..."
   }
   ```

Git ignores this file, so it is not uploaded. To use live mode, add
`--dart-define-from-file=secrets.json` to every `flutter run` and `flutter build` command.

### Step 4. Run the app

Choose one of the options below. Run every command inside the `app` folder.

#### Option A. On an Android phone (recommended)

The phone needs Android 7.0 or newer. Menu names can differ a little between phone brands.

1. On the phone, open **Settings > About phone** and tap **Build number** 7 times. On some phones it is
   under **Software information**.
2. Go back to Settings, open **Developer options** and turn on **USB debugging**.
3. Connect the phone to the computer with a USB cable. Tap **Allow** on the phone.
4. Run `flutter devices` and check that your phone is in the list.
5. Run one of these commands.

   ```powershell
   flutter run --dart-define-from-file=secrets.json      # live mode
   flutter run                                           # sample mode
   ```

Push alerts also need the file `app/android/app/google-services.json` from
[Firebase](#step-5-set-up-push-alerts-firebase). Without it, the app still runs with push alerts off.

#### Option B. Install an APK without a cable

An APK is the file that installs an app on Android.

1. Build it with this command.

   ```powershell
   flutter build apk --release --dart-define-from-file=secrets.json
   ```

2. Find the file at `app\build\app\outputs\flutter-apk\app-release.apk`.
3. Send it to the phone, for example through Google Drive or a USB cable.
4. Tap the file on the phone and tap **Install**. If the phone blocks it, tap **Settings**, turn on
   **Allow from this source**, then go back and tap **Install** again.

**Before you share an APK**

- An APK built with `secrets.json` uses your real database. Anything the other person saves is kept there.
- They need Android 7 or newer. Staff pages also need a [staff login](#step-9-create-a-staff-login), so give
  them a test account.
- Never share `logger/.env`, because its secret key can change the whole database.
- Make your own signing key first, with the steps in
  [release-signing-key.md](docs/release-signing-key.md). Without it, the release build uses the test key
  of your PC, which has a password that everyone knows.

**Google's rules for APKs (checked 28 Dec 2026)**

| Rule | When | Effect on this app |
|---|---|---|
| Developer check for apps from certain app stores | From 30 Sep 2026 in Brazil, Indonesia, Singapore and Thailand | None for an APK sent directly |
| The same check for all apps on certified Android phones | 2027, no exact date given | An unregistered app needs a one-time wait of one day on the phone, or a USB install with `adb` |
| Play Protect blocks risky APKs in Malaysia | Since April 2026 | Low risk, because the app does not ask for SMS or similar permissions |

Google offers a free limited account for students and hobbyists, with no government ID. Its pages disagree
on the limit, which is 20 phones on one page and 50 on others. Sources are
[Google's announcement](https://android-developers.googleblog.com/2026/06/android-developer-verification.html),
[Google's FAQ](https://developer.android.com/developer-verification/guides/faq) and
[Google Malaysia on Play Protect](https://malaysia.googleblog.com/2026/04/google-launches-enhanced-protection-in.html).

#### Option C. On the Android emulator

An emulator is a phone that runs on your computer screen.

1. In Android Studio, click **More Actions > Virtual Device Manager**, then create a device.
2. Choose a Pixel phone and a system image with **Google Play** (API 34 or newer), because push alerts
   need Google Play services. Finish the setup.
3. Click the play button beside the new device and wait for it to start.
4. Run the same `flutter run` command as in Option A.

- **Allow the connection.** If the emulator asks **Allow USB debugging**, tap **Allow**. Until then,
  `adb devices` shows it as `unauthorized`.
- **Memory.** The emulator used about 4.5 GB on a 16 GB laptop, so close Chrome and other heavy programs
  first.
- **Set a location.** The emulator has no GPS. Click the three dots (**⋯**) beside it, open
  **Location**, and set a point such as `3.0185, 101.5310` (Taman Sri Muda).
- **Test the fingerprint lock.** In the emulator's **Settings > Security**, set a screen PIN and add a
  fingerprint. When the app asks for it, click **⋯ > Fingerprint > Touch sensor**.
- **Test location sharing with one emulator and one phone.** Install the same live APK on both and follow
  M-LOC1 to M-LOC3 in the [UI test plan](docs/ui_test_plan.md). You can also set the emulator's place with
  `adb -s emulator-5554 emu geo fix 101.5310 3.0185`, where longitude comes first.
- **Storage.** Allow about 14 GB. The Android files and emulator program take about 4 GB, and the virtual
  phone can grow to 10 GB. **Wipe Data** in Virtual Device Manager frees the space the phone has used.

#### Option D. In VS Code

1. Open VS Code and click the **Extensions** icon on the left. Search for **Flutter** and install the one
   by Dart Code.
2. Click **File > Open Folder** and choose the `app` folder, not the main project folder.
3. Click the device name at the bottom right and choose your phone or emulator.
4. Press **F5**. This runs *Flood app* in live mode, so `secrets.json` must exist.

#### Option E. In a web browser or on Windows (preview only)

```powershell
flutter run -d chrome --dart-define-from-file=secrets.json
flutter run -d windows --dart-define-from-file=secrets.json
```

- These have no push alerts, household lock or contact picker.
- In Chrome, press **F12** and click the phone icon to see the phone layout.
- For Windows, first install Visual Studio with **Desktop development with C++** ticked.

### Show your phone screen on the computer

[scrcpy](https://github.com/Genymobile/scrcpy) is a free, open-source program that shows an Android phone
on the computer. It takes about 26 MB, and you do not need to install an app on the phone. Install it once
with this command, then open a new PowerShell window.

```powershell
winget install --id Genymobile.scrcpy -e
```

#### With a cable

1. Turn on **USB debugging** as in steps 1 and 2 of
   [Option A](#option-a-on-an-android-phone-recommended).
2. Connect the phone with a USB cable, unlock it and tap **Allow**.
3. Run `scrcpy --select-usb`.

#### Without a cable (Android 11 or newer)

The commands below use `adb`, which is in the `platform-tools` folder of the Android SDK. If PowerShell does
not recognise `adb`, add that folder to **Path**.

1. Connect the phone and the computer to the same Wi-Fi.
2. On the phone, open **Developer options > Wireless debugging** and turn it on.
3. Pair them, which is needed only the first time. On the phone, tap **Pair device with pairing code**. Run
   this command with the address shown there, then type the code.

   ```powershell
   adb pair PHONE-IP:PAIRING-PORT
   ```

4. Run `adb devices`. If the phone is not listed, connect it with the address on the main **Wireless
   debugging** page. Its port is different from the pairing port.

   ```powershell
   adb connect PHONE-IP:PORT
   ```

5. Run `scrcpy --select-tcpip`.

#### Useful options

| What you want | Command |
|---|---|
| A lighter picture when it lags | `scrcpy --max-size=1024 --video-bit-rate=2M --max-fps=30` |
| Save a video for a demo | `scrcpy --record=demo.mp4` |

- **Control the phone.** Click to tap, drag to swipe, right-click to go back, and type with your keyboard.
  Close the window to stop.
- **Privacy.** Messages and notifications also appear on the computer and in recordings, so turn on
  **Do Not Disturb** first.

### If something goes wrong

| Problem | What to do |
|---|---|
| `flutter` is not recognised | Add Flutter's `bin` folder to **Path** in the Windows environment variables, then open a new PowerShell window. |
| The phone is not in `flutter devices` | Unlock it, check that **USB debugging** is on, and tap **Allow**. Try another cable, because some cables only charge. |
| Live mode shows made-up stations | Build again with `--dart-define-from-file=secrets.json`. |
| `secrets.json` is not found | Go into the `app` folder first, and check that the file is not named `secrets.json.txt`. |
| The build fails inside `.gradle\caches\...\transforms` | Close VS Code and Android Studio, and end any `java` process in Task Manager. Delete that `transforms` folder, run `flutter clean`, then build again. |
| "No forecast for this area right now" | The place is a rain gauge, or its river sensor has sent nothing for over 3 hours. Choose another river station. |

---

## Backend setup (live mode)

Do this only if you are making your own Supabase project. If the project already exists, you only need
its two values for [`secrets.json`](#step-3-choose-sample-mode-or-live-mode).

Keep these secret values out of the app, the code, screenshots and chats. They are the Supabase secret
key, the GitHub token, the Firebase service account file, `ALERTS_CRON_SECRET` and the forecast signing
key.

### Step 1. Create the Supabase project

1. Go to https://supabase.com/dashboard and sign in.
2. Click **New project**. Type a name, create a database password and save it somewhere safe.
3. Choose a region near Malaysia, such as Singapore, then click **Create new project**. Wait until it is
   ready.
4. In the left menu, click **Authentication > Sign In / Providers**. Turn on **Allow anonymous sign-ins**
   and save. The app needs this, because the public uses it without an account.

### Step 2. Create the tables

First, make the key that encrypts private details. Click **SQL Editor**, open a new query, paste this line
and click **Run**. Do this **once only**, and do not save the key anywhere else.

```sql
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'column_encryption_key');
```

Then run each file below **in this order**. For each one, open the file on your computer, copy everything,
paste it into a new query and click **Run**. Wait for the success message before the next file. If you see
an error, stop and fix it first, because later files depend on earlier ones.

| No. | File in `supabase/` | What it adds |
|---|---|---|
| 1 | `schema.sql` | Main tables and access rules |
| 2 | `readings.sql` | River and rain readings |
| 3 | `staff_districts.sql` | Staff see only their own area |
| 4 | `alerts.sql` | Push alert rules |
| 5 | `routing.sql` | Limits on route requests |
| 6 | `public_reports.sql` | "We're coming" headcounts. Its flood report part is no longer used. |
| 7 | `household_groups.sql` | Age groups, pets and needs |
| 8 | `places.sql` | Relief centres, stores and Melaka |
| 9 | `sources.sql` | National station ids, for the second data source |
| 10 | `reading_problems.sql` | Why a station has no usable level |
| 11 | `security.sql` | Encryption of headcount notes and staff phone numbers |
| 12 | `family.sql` | Family list and encrypted live location |
| 13 | `shelter.sql` | Matching families to centres with space |
| 14 | `report_triage.sql` | Report limits. The app no longer uses it, but later files are tested with it. |
| 15 | `weather.sql` | 3-day rain forecast |
| 16 | `jkr.sql` | JKR flood and road reports |
| 17 | `flood_events.sql` | One row for each flooded spot |
| 18 | `flood_status.sql` | Ongoing and settled floods |
| 19 | `relief_supplies.sql` | Relief supply list |
| 20 | `arrivals.sql` | Places held for 6 hours, and staff check-in |
| 21 | `durations.sql` | How long a river has been high, and how long it has rained |
| 22 | `training.sql` | Other states' readings, for model training only |
| 23 | `input_safety.sql` | Refuses unsafe typed text |
| 24 | `live_updates.sql` | Staff changes reach open apps at once |
| 25 | `security_2.sql` | Limit on unconfirmed sign-ups, robot check, new invite link after a removal, and *Delete my data* |
| 26 | `staff_changes.sql` | Record of what staff changed |
| 27 | `flood_news.sql` | News headlines of floods in Selangor and Melaka |

To see which files a database is still missing, run `check_files.sql`. It changes nothing.

Run files 25 and 26 on the day that phones get the new app. After file 25, an older app can no longer
send "We're coming".

The other SQL files in the folder are used in later steps. Do **not** run `jkr_schedule.sql`, because JKR
blocks Supabase and GitHub. Skip `melaka_duplicates_cleanup.sql` too, because it was a one-time fix for
the original project.

The studies behind these rules are listed in the first lines of each file.

### Step 3. Start the data logger (GitHub)

The logger reads JPS every 15 minutes and saves the readings in Supabase. It runs free on GitHub Actions
when the repository is **public**.

**3a. Add the two secrets**

1. In Supabase, open **Project Settings > API Keys** and copy the **Secret key**, which starts with
   `sb_secret_`.
2. On GitHub, open your copy of the repository. Click **Settings > Secrets and variables > Actions**.
3. Click **New repository secret**. In *Name* type `SUPABASE_URL`, paste your Project URL in *Secret*, and
   click **Add secret**.
4. Do the same for `SUPABASE_SECRET_KEY`, using the secret key.

**3b. Run it once by hand**

1. Click the **Actions** tab. If GitHub asks, allow workflows to run.
2. On the left, click **Log JPS Selangor and Melaka readings**, then **Run workflow** twice.
3. Wait for a green tick. In Supabase, open **Table Editor > jps_stations** and check that it has rows.

**3c. Run it every 15 minutes**

GitHub's own timer often runs late, so Supabase starts the logger instead.

1. On GitHub, click your profile picture, then **Settings > Developer settings > Personal access tokens >
   Fine-grained tokens > Generate new token**.
2. Type a name and choose an expiry date. Note the date, because the logger falls back to GitHub's slow
   timer when the token expires.
3. Under **Repository access**, choose **Only select repositories** and pick this repository.
4. Under **Permissions**, add **Actions** and set it to **Read and write**. Click **Generate token** and
   copy it.
5. Open `supabase/logger_schedule.sql` and copy it into the Supabase **SQL Editor**. In the editor, replace
   `PASTE-YOUR-GITHUB-TOKEN-HERE` with your token. If your repository is not
   `scenery9/fyp-flood-system`, change that part of the web address too. Click **Run**.
6. Run `supabase/latest_snapshot.sql`, which makes the station list load quickly.
7. Run `supabase/cron_cleanup.sql`, which deletes old timer logs every Sunday.
8. Run `supabase/flood_news_schedule.sql`, which looks for flood news and open relief centres every 3 hours. It
   uses the same token.

Paste the token only in the SQL Editor. Do not save it in the file, because the file is on GitHub.

### Step 4. Add the relief centres

1. On GitHub, click **Actions > Upload relief centres and resource points > Run workflow**.
2. Wait for the green tick, then check **Table Editor > evacuation_points** in Supabase.

To change the list later, edit `places/centres.csv` and push it to GitHub. The rules for each column are in
[places/README.md](places/README.md).

### Step 5. Set up push alerts (Firebase)

1. Go to https://console.firebase.google.com and create a project. The free plan is enough.
2. Add an app and choose the **Android** icon. For the package name, type `com.scenery9.floodready`.
3. Click **Download google-services.json** and put the file in `app/android/app/`.
4. Click the gear icon, then **Project settings > Service accounts > Generate new private key**. A second
   JSON file downloads. You need it in Step 6. It is a secret, so do not put it in the project folder.

### Step 6. Set up routes and alert sending (Edge Functions)

Edge Functions are small programs that run on Supabase, so their keys never reach the phone.

1. Create a free account at https://account.heigit.org and copy your openrouteservice API key.
2. Make a long random text by running this in PowerShell, then copy the result.

   ```powershell
   [guid]::NewGuid().ToString() + [guid]::NewGuid().ToString()
   ```

3. In Supabase, click **Edge Functions > Secrets** and add these three.

   | Name | Value |
   |---|---|
   | `ORS_API_KEY` | The openrouteservice key |
   | `FIREBASE_SERVICE_ACCOUNT` | Everything inside the service account JSON file from Step 5 |
   | `ALERTS_CRON_SECRET` | The random text |

4. In PowerShell, go to the main project folder and run these commands one at a time. Your project ref is
   the part before `.supabase.co` in the Project URL.

   ```powershell
   npx supabase login
   npx supabase link --project-ref YOUR-PROJECT-REF
   npx supabase functions deploy route --no-verify-jwt
   npx supabase functions deploy send-alerts --no-verify-jwt
   ```

   `--no-verify-jwt` is correct here, because both functions do their own check.
5. Copy `supabase/alerts_schedule.sql` into the **SQL Editor**. In the editor, replace the two values marked
   `<<<` with your Project URL and the same random text, then click **Run**. Do not save them in the file.

### Step 7. Turn on the AI forecast

This needs about two weeks of readings first. Until then, the app shows a clearly marked practice forecast.

1. In the **SQL Editor**, run this to make a public folder for the forecast file.

   ```sql
   insert into storage.buckets (id, name, public)
   values ('forecasts', 'forecasts', true)
   on conflict (id) do nothing;
   ```

2. Make a signing key, so phones can tell that a forecast is genuine. The steps are in
   [forecast-switch-plan.md](docs/forecast-switch-plan.md), section 2b. Add `FORECAST_SIGNING_KEY` and
   `FORECAST_KEY_ID` on GitHub the same way as in Step 3a, then build the app again.
3. On GitHub, click **Actions > Publish AI forecast > Run workflow** and wait for the green tick.
4. Run `supabase/forecast_schedule.sql` in the SQL Editor, so the forecast runs every hour. It uses the
   token from Step 3c. If your repository has a different name, change it in the web address first.

### Step 8. Log JKR floods (optional)

JKR's website blocks cloud servers, so this part runs on a Windows computer in Malaysia.

1. In the `logger` folder, run `pip install -r requirements.txt`.
2. In the same folder, create a file named `.env` with these two lines. Git ignores this file.

   ```
   SUPABASE_URL=https://YOUR-PROJECT-REF.supabase.co
   SUPABASE_SECRET_KEY=sb_secret_...
   ```

3. Open `logger/run_jkr_local.ps1` and change the `$python` line to where Python is on your computer. Run
   `where.exe python` to find it.
4. Test it with `powershell -ExecutionPolicy Bypass -File run_jkr_local.ps1`, then look at the end of
   `jkr_local.log` for errors.
5. Open **Task Scheduler** from the Start menu and click **Create Basic Task**. Choose **Daily** at 12:30,
   then **Start a program**. In *Program* type `powershell`. In *Arguments* type
   `-ExecutionPolicy Bypass -File "FULL-PATH\logger\run_jkr_local.ps1"` with your own path. Make a second
   task for 21:30.

### Step 9. Create a staff login

Staff need a login to change relief centres. Create a **Super Admin** first, because this role can manage
every centre. The example uses the username `admin1`.

**Create the login**

1. In Supabase, click **Authentication > Users > Add user > Create new user**.
2. In **Email**, type `admin1@staff.floodready.invalid`. You can change `admin1`, but keep the part after
   `@` exactly as it is. Use 3 to 30 small letters, numbers, dots or underscores.
3. Type a password with at least 8 characters. Include a capital letter, a small letter, a number and a
   symbol.
4. Tick **Auto Confirm User** and click **Create user**.

**Give it a role**

5. Click **SQL Editor**, open a new query, paste this and click **Run**.

   ```sql
   insert into public.staff_profiles (id, full_name, username, role)
   select id, 'Main Admin', 'admin1', 'super_admin'
   from auth.users
   where email = 'admin1@staff.floodready.invalid'
   returning username, role;
   ```

6. Check that you see one row. If you see no rows, the email does not match the one in step 2.

**Sign in and test**

7. Build the live app and install it on two phones ([Option B](#option-b-install-an-apk-without-a-cable)).
8. On one phone, tap **More**, then tap **Relief centre staff** 5 times quickly.
9. Type `admin1` (without the `@` part) and the password, then tap **Sign in**.
10. Open the same relief centre on both phones and change its people count on the staff phone. The other
    phone should change within a few seconds without a refresh. Tap **Undo** afterwards, because this is
    real data.

The [staff login guide](docs/staff-login-guide.md) also shows how to add a Coordinator or Field Officer,
switch off a login, and fix sign-in problems.

---

## Tests

GitHub runs all of these on every push (`.github/workflows/test.yml`). To run one yourself, open PowerShell
in the main project folder and paste its command. For the Python parts, first run
`pip install -r requirements.txt` in the same folder.

| Part | Command |
|---|---|
| Logic (`flood_core`) | `cd packages/flood_core; dart pub get; dart test` |
| App (widgets and flows) | `cd app; flutter test` |
| ML pipeline | `cd ml; python -m pytest -q` |
| Logger | `cd logger; python -m pytest -q` |
| Database rules (RLS, alerts, routing, reports, places) | `cd supabase/test; npm install; npm test` |
| Edge Functions | `cd supabase/functions; node --test tests/*.test.ts` |

The test plan IDs (TP1–TP108, SQL1–SQL10, ML1–ML10, LG, AR, PL, RP, AL, RT, EF, RA, SD, SH) and what each
one checks are listed in [docs/development-log.md](docs/development-log.md). The manual UI
checks are in [docs/ui_test_plan.md](docs/ui_test_plan.md).

---

## Limitations

**AI forecast**
- The model has learned from only a few weeks of readings (logging began 17 Nov 2026), so treat its
  forecasts as early results. Results printed from practice data are not findings.
- The real model is trained on, and forecasts, every station in `ml/stations_training.json` (170 on 28 Dec 2026).
  A daily job (`logger/jps_logger/station_list.py`) adds and removes stations by itself, see
  [docs/stations-without-forecast.md](docs/stations-without-forecast.md).
  Only Taman Sri Muda (`BKLG0002L`) has upstream links (Puchong Drop and USJ 1), and those
  still need to be checked on a map. Isolated faulty readings (e.g. 32.8 → 16.0 → 32.7 m)
  are left out of training, but a wrong value that holds (BPTL0006L at 34.2 m, normal 14.6 m)
  is kept by design and still affects the scores; see [docs/dev-roadmap.md](docs/dev-roadmap.md).
- The level model has a fixed **3-hour horizon** and gives a single likely range.
- The **chance of flood in the next 24 hours** (`ml/flood_ml/probability.py`) is a separate
  XGBoost classifier per JPS level, calibrated on the newest day it did not learn from. "Flood"
  in the headline means the river reaching **Warning (Amaran)**; Alert and Danger are shown
  beside it, never higher than the level below. The app says it as a band (Low < 10%,
  Moderate 10-30%, High 30-60%, Very high >= 60%) with up to 3 reasons for and 1 against,
  grouped from the TreeSHAP values (e.g. "Moderate rain without a break for 7 hours").
  On unseen test days (23-24 Nov) the Warning chances matched what happened (stated 17% /
  41% / 72%, happened 21% / 39% / 71%), but are only slightly better than
  always stating the average rate (Brier skill 0.07); Alert is better (skill 0.15); Danger is barely better than the
  average rate (skill 0.01), so it is shown small. Treat all three as rough until more days
  are logged; the check is in `docs/rain-forecast-evidence.md`, section 3b.
- If a sensor is offline for **over 3 hours**, that station gets no forecast. Missing rain
  gauges are not replaced by nearby ones yet.
- The forecast file is signed (Ed25519, `ml/flood_ml/sign.py`). The app refuses a file with a missing or
  wrong signature and shows the practice forecast instead.
- Inputs are chosen on the newest training days, each predicted by a model trained only on
  earlier days (`train.choose_inputs`), judged first on high-water hours and new Alert crossings
  (`scoring.py`). Candidates: measured level + rain, + rain history (continuous rain, antecedent
  precipitation index), + next-day or 3-day forecast, and a residual correction that can only
  switch itself on when it helps (`residual.py`). On the first 8 logged days the forecast did
  not help on unseen days, so the 3 h model uses measured level and rain only (no forecast); it is re-decided as
  more days are logged. Why each input: [docs/literature.md](docs/literature.md).
  MET Malaysia publishes no past forecasts, so its inputs fill in only as the logger runs.

**Data**
- Data comes from public JPS pages and APIs, which can be late, wrong, stuck or blocked.
  GitHub may start scheduled runs 15–30 minutes late, so an alert can arrive up to about
  30 minutes after the river changes.
- JPS Melaka updates about once an hour.
- Rain bands are provisional. Rain is shown but does not change the river risk level.
- Home area cards show rain from the station's own gauge or the nearest reporting gauge
  within 10 km (named, with its distance). The station lists and station page show only a
  station's own gauge. Saved-area cards on Home do not yet open the station page when tapped
  (it opens from lists, the map and the High-risk list).

**Platforms**
- Push notifications are **Android only**; an iPhone needs an Apple developer account.
- Web and Windows are previews without phone features.

**Backend**
- Tapping 5 times only hides the staff page. The sign-in and the database rules are the lock.
- Each phone is an anonymous Supabase user, and reinstalling creates a new one.
- The hidden robot check before "We're coming" slows down fake sign-ups but does not stop them. Unconfirmed
  sign-ups therefore count for at most half of a centre's free places.
- Offline QR warnings, tappable family links and staff fingerprint sign-in are built but switched off. The
  setup steps are in [docs/fyp2-security-steps.md](docs/fyp2-security-steps.md).
- Free-plan limits:
  - Supabase becomes read-only at 500 MB, so the logger moves readings older than 14 days into `data/`.
    `supabase/storage_check.sql` shows the size of each table and gives back empty space.
  - Supabase pauses after 7 days idle; the logger's writes keep it active.
  - Supabase Realtime allows about 200 open apps at once; the rest update every 15 minutes.
  - openrouteservice allows about 2,000 routes a day, shared by every user.
  - GitHub disables scheduled workflows after 60 days without a commit.

---

## More documents

- [docs/staff-login-guide.md](docs/staff-login-guide.md): how to create, test and switch off a staff login.
- [docs/fyp2-security-steps.md](docs/fyp2-security-steps.md): security setup left for FYP2.
- [docs/release-signing-key.md](docs/release-signing-key.md): how to make the app's signing key.
- [docs/forecast-switch-plan.md](docs/forecast-switch-plan.md): moving the AI forecast from
  practice to the real model.
- [docs/development-log.md](docs/development-log.md): the build history (rounds 1–8), detailed
  setup notes and every test-plan table.
- `docs/daily-updates.md`, `docs/references.md` and `docs/literature.md`: private notes that are kept on the
  owner's computer, so links to them do not open on GitHub.
- [docs/ui_test_plan.md](docs/ui_test_plan.md): manual UI test plan.
- [places/README.md](places/README.md): relief centre and resource point files.

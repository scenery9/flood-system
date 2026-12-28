# Test plan: app screens and navigation (TP43–TP62)

Continues the numbering in the main README (TP1–TP42). **Auto** cases run with
`flutter test` (app) or `dart test` (flood_core). **Manual** cases need a real Android
phone because they use the fingerprint prompt, the phone dialer, SMS, Google Maps or
TalkBack. All data is SAMPLE data (Segamat stations, made-up relief centres, practice
forecast).

How to run:

    cd packages/flood_core
    dart test test/preparedness_test.dart test/forecast_fields_test.dart   # TP44-TP46, TP60
    cd ../../app
    flutter pub get
    flutter test                                 # TP43, TP47-TP59, TP57b, TP61, TP62

Test household used by the app tests: 4 people, someone 60+, lift
from family or neighbour (no own car). Saved areas: Kg. Awat (Danger), Buloh Kasap
(Alert), Kajang (Normal).

## Summary

| Plan | What it checks | File | Auto | Manual |
|---|---|---|---|---|
| TP43 | Household lock screens (reached from More) | app/test/widget_test.dart | 6 | M1–M3 |
| TP44 | Household profile model | flood_core/test/preparedness_test.dart | 5 | – |
| TP45 | Personalised checklist rules | flood_core/test/preparedness_test.dart | 8 | – |
| TP46 | Checklist progress and saving | flood_core/test/preparedness_test.dart | 8 | – |
| TP47 | First launch: household form | app/test/ui_test.dart | 3 | – |
| TP48 | Bottom menu (4 tabs) | app/test/ui_test.dart | 3 | M4 |
| TP49 | Home area card: arrows, dots, swipe | app/test/ui_test.dart | 4 | – |
| TP50 | Saved areas: change, remove, add, limit | app/test/ui_test.dart | 4 | – |
| TP51 | AI forecast and "Why does the AI say this?" | app/test/ui_test.dart | 3 | – |
| TP52 | Station detail: save, copy to share | app/test/ui_test.dart | 1 | M5 |
| TP53 | Prepare checklist: levels, ticks, clear | app/test/ui_test.dart | 4 | – |
| TP54 | Step by step (one page per item) | app/test/ui_test.dart | 3 | – |
| TP55 | Household details hidden until unlocked | app/test/ui_test.dart | 3 | M1 |
| TP56 | Household form: limits and choices | app/test/ui_test.dart | 2 | – |
| TP57 | Centres: map, layers, directions | app/test/ui_test.dart | 3 | M6 |
| TP58 | SOS: hold, tap sheet, SMS location | app/test/ui_test.dart | 5 | M7, M8 |
| TP57b | Route inside the app (street map, steps) | app/test/ui_test.dart | 3 | M13, M14 |
| TP59 | More: text size, contrast, language, alerts, info pages | app/test/ui_test.dart | 6 | M9–M12 |
| TP60 | Forecast fields for translated AI text | flood_core/test/forecast_fields_test.dart | 2 | – |
| TP61 | Read aloud for the AI forecast | app/test/ui_test.dart | 4 | M15 |
| TP62 | Phone location with saved-area fallback | app/test/ui_test.dart | 3 | M16 |
| TP107 | Weather: MET Malaysia rain radar and 3-hour nowcast | app/test/round7_ui_test.dart | 4 | M29-M33 |
| TP108 | Relief centre admin dashboard (practice data) | app/test/staff_dashboard_test.dart | 4 | 108.1-108.13 |
| TP109 | Danger: long rain means leave now | app/test/danger_rain_test.dart | 3 | 109.1-109.3 |
| TP110 | Ongoing floods from JKR (ongoing and settled apart) | app/test/flood_events_test.dart | 1 | 110.1-110.4 |
| TP114 | Choose a place on the map instead of GPS | app/test/choose_location_test.dart | 5 | 114.1-114.5, M34 |
| TP116 | Alerts list: your order, swipe to remove, View all | app/test/alerts_list_test.dart, packages/flood_core/test/alert_list_test.dart | 2 + 5 | 116.1-116.6 |
| TP118 | News reports on Ongoing floods: opens the article, not confirmed, empty, failed, loading, large text | app/test/news_reports_test.dart, packages/flood_core/test/news_reports_test.dart | 7 + 2 | M35 |
| TP117 | Why the AI says this: help pop-up and reading detail pages | app/test/forecast_reason_test.dart, packages/flood_core/test/reading_history_test.dart | 4 + 4 | 117.1-117.5 |

## Cases

### TP43 Household lock screens
| ID | Steps | Expected |
|---|---|---|
| 43.1 | More > Household and transport (first visit) > Not now | Question shown, then details; no phone prompt |
| 43.2 | Turn on, go back, open again | One phone prompt only, details both times |
| 43.3 | Lock on, prompt fails, then Unlock with prompt passing | "Household details are locked", then details |
| 43.4 | Tick "Don't ask me again" > Not now; restart app | Not asked again |
| 43.5 | Lock on, phone has no screen lock > Skip for now | Set-up message, then details |
| 43.6 | More > Lock switch off with failed prompt, then passing prompt, then on | Stays on with message; turns off; turns on |

### TP44 Household profile
| ID | Steps | Expected |
|---|---|---|
| 44.1 | New profile | 1 person, own car, no needs |
| 44.2 | Save and read back | Same values |
| 44.3 | Damaged saved values | Defaults used |
| 44.4 | People 0, 31, 30 | 0 and 31 fall back to 1; 30 kept |
| 44.5 | Transport lift / none / motorcycle | Lift and none need help to leave |

### TP45 Personalised checklist
| ID | Steps | Expected |
|---|---|---|
| 45.1 | Each level, no profile | Every level has items |
| 45.2 | Household with every need | Ids unique, start with the level name |
| 45.3 | No profile | No personal items, no reasons |
| 45.4 | No profile, or any profile | Go-bag lists daily medicine for 7 days and the oxygen or machine battery |
| 45.5 | No own transport | Driver items and "Leave early"; no "Move your vehicle" |
| 45.6 | Own car | "Move your vehicle"; no driver items |
| 45.7 | Older adult, child, mobility aid, pet | Each adds its items |
| 45.8 | Malay / Chinese, household with every need | Every item, how-to and reason has its own Malay and Chinese text |

### TP46 Checklist progress and saving
| ID | Steps | Expected |
|---|---|---|
| 46.1 | Before the form is saved | No profile, not skipped |
| 46.2 | Save, restart | Same profile |
| 46.3 | People 0, 31, 1, 30 | 0 and 31 refused with a message |
| 46.4 | Skip, then save, then skip | Skip remembered until saved; ignored after |
| 46.5 | Tick, untick, restart | Only ticked items kept |
| 46.6 | Unknown item id | Refused |
| 46.7 | Damaged saved list | Unknown ids ignored |
| 46.8 | Clear one level | Other levels kept |

### TP47 First launch
| ID | Steps | Expected |
|---|---|---|
| 47.1 | Start with no household saved | "About your household" form; no menu |
| 47.2 | Save and continue | Profile saved; Home opens |
| 47.3 | Skip for now | Home opens; skip remembered |

### TP48 Bottom menu
| ID | Steps | Expected |
|---|---|---|
| 48.1 | Tap Home, Prepare, Centres, More | Each tab's own screen |
| 48.2 | Measure each tab | At least 48 x 48 |
| 48.3 | Home > Go to relief centre; More > Relief centres | Centres tab opens |

### TP49 Home area card
| ID | Steps | Expected |
|---|---|---|
| 49.1 | Open Home | Kg. Awat: "Danger", 19.97 m, "Danger from 19.95 m" |
| 49.2 | Next arrow, previous arrow, third dot | Area 2, area 1, area 3; no next arrow on the last |
| 49.3 | Swipe left on the card | Next area |
| 49.4 | No saved areas > Add an area | Message, then Saved areas page |

### TP50 Saved areas
| ID | Steps | Expected |
|---|---|---|
| 50.1 | Change area > tap Buloh Kasap | Back on Home showing Buloh Kasap |
| 50.2 | Remove Kajang | Removed from saved list |
| 50.3 | Add an area > search "segamat kecil" > Add | Only matching stations; added |
| 50.4 | 5 areas saved | Add button turned off |

### TP51 AI forecast and explanation
| ID | Steps | Expected |
|---|---|---|
| 51.1 | Home forecast card | Answers only: the 3-hour sentence, "Chance of flood near (river) in the next 3 hours" with its % and "Flood here means the river reaching the JPS Danger level", practice label, Read aloud, *Why does the AI say this?* No gauge, range or source lines |
| 51.2 | Why does the AI say this? > How the prediction works | Switch *Next 3 hours* / *Next 24 hours*; reasons with up/down meaning; explanation page |
| 51.4 | Why screen, *Next 3 hours* | Gauge (now vs in 3 hours, next hour), "19.90 – 20.18 m", the 3-hour flood chance (Warning headline, Alert and Danger beside it) |
| 51.5 | Why screen, *Next 24 hours* | Full 24-hour block (river, distance, "From N past hours...", higher river nearby), 24-hour flood chance, rain forecast and reasons |
| 51.6 | River at Normal, Why screen > *Next 24 hours* | Heading reads "What could change the risk here" (not "Why this area is at risk"); card names the station, district and state; Open-Meteo lines say "at (station)", MET lines say "(district) district" |
| 51.7 | Station page > AI forecast | "In 1 hour (time), about 19.99 m" under the 3-hour forecast. No line when there is no 1-hour forecast |
| 51.3 | Area with old data and no forecast | "No recent data"; "No forecast for this area right now" |

### TP52 Station detail
| ID | Steps | Expected |
|---|---|---|
| 52.1 | High risk now > Buloh Kasap > Save > Copy status | 35.0 mm/h shown; saved; clipboard has "Status: Alert (Waspada)" |

### TP53 Prepare checklist
| ID | Steps | Expected |
|---|---|---|
| 53.1 | Open Prepare (area at Danger) | "When river is at Danger", "0 of 2 done" (3 safety cards not counted), household item listed |
| 53.2 | Tap Alert | Alert list, "0 of 6 done", driver item |
| 53.3 | Tick an item; Clear ticks > Clear | "1 of 2 done" and saved; asks first; back to 0 |
| 53.4 | Home checklist card | Same progress; Open checklist goes to Prepare |

### TP54 Step by step
| ID | Steps | Expected |
|---|---|---|
| 54.1 | Item 1 done > Go step by step > Mark as done | Opens on "Step 2 of 2"; summary page; saved |
| 54.2 | Skip, Back, Skip to the end > Back to checklist | Steps 1-2-1; summary "5 still to do"; back to list |
| 54.3 | Tap the third item in the list | Opens on "Step 3 of 5" |

### TP55 Household details on Prepare
| ID | Steps | Expected |
|---|---|---|
| 55.1 | Open Prepare (locked) | "4 people", "Details hidden for privacy", no reasons |
| 55.2 | Show > phone prompt passes > back | Needs, transport and reasons now shown |
| 55.3 | Lock turned off | Details shown, no prompt |

### TP56 Household form
| ID | Steps | Expected |
|---|---|---|
| 56.1 | Minus at 1; plus 29 times | Minus off at 1; stops at 30, plus off |
| 56.2 | Has a pet + No transport > Save | Saved; Warning list gains "Bring your pet" |

### TP57 Centres
| ID | Steps | Expected |
|---|---|---|
| 57.1 | Open Centres > Directions in Google Maps | Nearest open centre (SK Buloh Kasap) chosen; Google Maps link to it |
| 57.2 | Tap Dewan Jementah in list; tap the Kg. Awat pin | Card shows "Opens only if…"; then "No space left…" |
| 57.3 | Rain layer; Highest risk; 30 km; River layer; tap a river pin | Nearest first within 10 km (35.0 mm/h, not 65.0); heaviest first; "8.00 m → 8.52 m ↑" with a % bar; station page |

### TP57b Route inside the app
| ID | Steps | Expected |
|---|---|---|
| 57b.1 | Centres > Show route > Open in Google Maps | "6.2 km · about 12 min by car", next step and all steps with distances; Google Maps link |
| 57b.2 | Route service fails > Try again | "Could not get the road route…"; route shows after retry |
| 57b.3 | No openrouteservice key > Prepare > Show route | "Road route inside the app is not set up yet." and Google Maps button |

### TP58 SOS
| ID | Steps | Expected |
|---|---|---|
| 58.1 | Tap SOS > Call 999 now | Dialer opened with 999; "Add emergency contact" offered |
| 58.2 | Hold SOS 2 seconds | Dialer opened with 999 |
| 58.3 | Hold under 1 second | Nothing called |
| 58.4 | Contact saved > SOS > Text my location | SMS to contact with Google Maps link |
| 58.5 | Dialer cannot open | Message to dial 999 yourself |

### TP59 More and settings
| ID | Steps | Expected |
|---|---|---|
| 59.1 | Text size Large | Text 1.3x; saved |
| 59.2 | High contrast on | White background theme |
| 59.3 | Default; Bahasa Melayu; 中文 | English by default; menu in Malay; menu, AI summary and checklist in Chinese |
| 59.4 | Notify me from > Danger only | Saved |
| 59.5 | Emergency numbers > call 994; contact "abc"; contact "012-345 6789" | Dialer with 994; refused; saved |
| 59.6 | How the prediction works, Where the data comes from, About, Saved areas | Each page opens and goes back |

### TP60 Forecast fields
| ID | Steps | Expected |
|---|---|---|
| 60.1 | Forecast file with 3 factors, one tiny | Current level given; kept factors in the same order as the reasons; tiny one dropped |
| 60.2 | No factors | Empty list |

### TP61 Read aloud
| ID | Steps | Expected |
|---|---|---|
| 61.1 | Home forecast card > Read aloud | Speaks name, summary, range, reasons and disclaimer in the app language |
| 61.2 | More > Slower speech on > Why page > Read aloud | Spoken slowly; setting saved |
| 61.3 | More > Read aloud off | No speaker buttons; saved |
| 61.4 | Phone has no voice for the language | Message on how to add a voice |

### TP62 Location
| ID | Steps | Expected |
|---|---|---|
| 62.1 | Phone location available | No notice; distances from the phone |
| 62.2 | Permission refused > Use my location (now allowed) | Notice says distances use your first saved area; asks again; notice goes |
| 62.3 | Location blocked for the app > Open settings | Phone's app settings open |

### TP75 Alerts without setup
| ID | Steps | Expected |
|---|---|---|
| 75.1 | Open the app (sample data) | "FloodReady" at the top; no alert banner |
| 75.2 | More > Alerts near you now | Now: Kg. Awat and Segamat Kecil; expected: Buloh Kasap "Warning expected"; tap a row opens the station |
| 75.3 | Notify me from Danger | Only Kg. Awat listed |

### TP76 Route kept on the phone
| ID | Steps | Expected |
|---|---|---|
| 76.1 | Open the app; route service then fails; Centres > Show route > Update route | Route saved after Home loaded; "No internet: showing the route saved…" with the same route |
| 76.2 | Bahasa Melayu; Show route | Next step "Mula di Jalan Awat"; steps in Malay; Read aloud reads from the next step |
| 76.3 | Centres list | "6.2 km · 12 min drive" once the route is known |
| 76.4 | Open with space only | Full and closed centres hidden |

### TP78 Headcount
| ID | Steps | Expected |
|---|---|---|
| 78.1 | Centres > Tell this centre we're coming > Not now > Adults + > Oxygen or machine on > Send | 4 people, 1 aged 60+, 1 adult, machine (medicine starts off); "1 of 4 counted" before; sent to SK Buloh Kasap; Arrived; Remove asks first |
| 78.2 | 2 people: +60+, +baby; then People − | Every group + stops at the total; lowering the total gives "1 of 1 counted" |

### TP79 Fewer things to type
| ID | Steps | Expected |
|---|---|---|
| 79.1 | Household form: 2 people > Adults + > Babies + > Pets + > Save | "2 of 2 counted"; Children + off; no medicine or machine switches; saved 1 baby, 1 adult, 1 pet |
| 79.4 | Prepare at Danger | Three tinted safety cards with no tick box; Call 999 opens the phone app with 999 |
| 79.5 | Prepare > Warning | Go-bag item shows "What to bring" including daily medicine for 7 days, if anyone takes it |
| 79.2 | Emergency numbers > Choose from contacts | Number from the phone's contacts saved |
| 79.3 | Add an area; Centres > River > star | Distances shown, nearest first; star saves the station |

### TP88 Location when the app opens
| ID | Steps | Expected |
|---|---|---|
| 88.1 | First launch, location not allowed > Allow location | "Use your location?" first; phone pop-up only after Allow; used from then on |
| 88.2 | Not now; reopen; tick Don't ask me again > Not now; reopen | Asked again on the second launch; not on the third |
| 88.3 | Agreed before, Android "Only this time" ended; reopen | Only the phone pop-up, no FloodReady screen |
| 88.4 | Pull to refresh with location not allowed | No pop-up |
| 88.5 | Blocked for good; Centres > Open settings | No question at launch; button opens the phone settings |
| 88.6 | More > Use my location automatically off, then on | Off: "You chose not to use your location", GPS not used; on: phone asked |

### TP89 Forecast as now and later
| ID | Steps | Expected |
|---|---|---|
| 89.1 | Home forecast card > Read aloud, then *Why does the AI say this?* | Read aloud says "Now 19.97 metres. By ..."; the Why screen shows "Now 19.97 m → By (time) 20.04 m", "Rising slowly (+7 cm)", "2 cm above the Danger line" |

### TP107 Weather: MET Malaysia rain radar
| ID | Steps | Expected |
|---|---|---|
| 107.1 | Home > Weather (location in the Peninsula) | Weather page opens on Peninsular |
| 107.2 | Tap Sabah & Sarawak | The Sabah & Sarawak radar picture is asked for; zoom starts fresh |
| 107.3 | No internet | "Radar not available" with an Open MET Malaysia button |
| 107.4 | Region from location | KL: Peninsular; Kuching or Kota Kinabalu: Sabah & Sarawak; no location or refused: Malaysia |
| 107.5 | Tap Next 3 hours | MET nowcast plays (all of Malaysia); region switch hidden; note says about 8 MB |
| 107.6 | Open Now and Next 3 hours | Picture fills the tall frame (full height, sides cut), the user's location in the middle |
| 107.7 | Place to picture position | KL at (288, 360) on the Peninsular picture; KL off the Sabah & Sarawak picture (view starts in the middle); KL, Kuching and Kota Kinabalu on the Malaysia and nowcast pictures |

### TP108 Relief centre admin dashboard (practice data)
| ID | Steps | Expected |
|---|---|---|
| 108.1 | More > tap *Relief centre staff* once | "For relief centre staff only"; nothing opens |
| 108.2 | Tap it 5 times quickly | *Relief centre admin* opens with the practice-mode banner |
| 108.3 | Overview | Same centres as the Centres tab: 3 / 4 open, 330 / 850 people; needs attention grouped (hall capacity, supplies, expiry, special needs) |
| 108.4 | Tap each Today tile | Open → Centres (Open); People → people per centre; Full → Centres (Full); Short → Supplies, short only |
| 108.5 | Centres > SK Buloh Kasap > Arrived | 120 → 121 of 400 people |
| 108.6 | Find centres with space (family of 4) | SMK Seri Segamat listed; full and closed centres not listed |
| 108.7 | Switch off *Open to evacuees*, go back to the Centres tab | Asks first; the public Centres tab shows it as not open |
| 108.8 | Supplies | Needs in packs (rice in 10 kg bags, water in 1.5 L bottles); *Meal packs* removes the rice target |
| 108.9 | Add stock > Rice > Size 5 kg > Blanket | Item name follows each change (Rice (10 kg bag), Rice (5 kg bag), Blanket) |
| 108.10 | Hold + in Add stock | Count goes up, faster the longer it is held; name can be left empty |
| 108.11 | Supplies > Sanitary pads | Counted in pads; 24 per person who needs them, 12 per unregistered person; give privately |
| 108.12 | Household form / We're coming: change the age groups and *Need sanitary pads* | Save / Send stay off until the groups add up (amber line); pads stop at adults + 60+ |
| 108.14 | Centres > We're coming | No oxygen or medicine questions; *Paracetamol* is one of the *What will you need?* choices; Supplies > Paracetamol needs 1 strip per family that ticked it |
| 108.13 | Text size Large | Overview tiles stack one per line; nothing cut off |

### TP109 Danger: long rain means leave now
| ID | Steps | Expected |
|---|---|---|
| 109.1 | Live build, area at Danger, its gauge had heavy rain for 12 h, rain forecast tomorrow | Red "Leave now, do not wait 30 minutes" card on Home and at the top of the Danger checklist, naming the rain spell |
| 109.2 | Same, but the forecast is dry | No card; the checklist keeps "leave if Danger lasts 30 minutes" |
| 109.3 | Airplane mode | No card, no error |

### TP110 Ongoing floods from JKR
| ID | Steps | Expected |
|---|---|---|
| 110.1 | Home > *Ongoing floods* (where *My areas* was) | List opens on *Ongoing (n)*; each row: road and district with the river peak as one coloured word beside it (e.g. red *Danger*), when reported, then depth and water rising/going down together |
| 110.2 | Tap *Settled (n)* | Only settled floods, each with the date and why (JKR completed / notice taken down / rivers at Alert or lower for 8 days) |
| 110.3 | Tap a flood | Status, reported time, *Settles by* date while ongoing, road status, and each JPS river within 15 km: *Now* with its one level tag first, *Highest* smaller below |
| 110.5 | Tap a river on the flood page | Opens that river's station page (rivers the app does not know have no arrow and do nothing) |
| 110.4 | Airplane mode, pull down | "Could not load flood reports. Pull down to try again." |

### TP111 Centre for the whole family, family list and location (test/family_ui_test.dart)
| ID | Steps | Expected |
|---|---|---|
| 111.1 | Centres, household of 4 | *For your group: 4 people*. *Nearest* = nearest open centre with room for all 4 (a full centre is skipped); *Less crowded, safer* = the server's score (distance, how full, river near it) when it is a different centre, else the first shows *Nearest and safest*; then *Or switch to* with up to 2 more; tapping one selects it |
| 111.2 | No open centre has room for the group; tap minus | "No open centre nearby has room for N people together..."; with fewer people a centre appears |
| 111.3 | Build without Supabase: Centres > *Family list and location* | "Family needs the live server..." |
| 111.4 | Family page | *Members* with *Quick invite* (admin), *Add family member: Up to 10 people*, each person with Admin/Member, age, *No phone app*, *Wheelchair*, *Away from home*; *You* badge on this phone |
| 111.5 | *Share location* switch | Sheet: only members with the app can be ticked; 1, 8 or 24 hours; after *Start sharing*: "While using app · until HH:MM · seen by ..."; the phone sends only encrypted data |
| 111.6 | *Find a centre for our family* | People away from home cannot be ticked; extra people and pets; *Less crowded, safer* (server chooses, shows the likely centre), *Nearest: ...*, or another nearby centre; after sending: centre name, people count and the reason (e.g. "Dewan A: full"); *We're not coming* asks first |

### TP112 Invite link (test/family_ui_test.dart FU6-FU8; see docs/family-invite-link.md)
| ID | Steps | Expected |
|---|---|---|
| 112.1 | Admin: *Quick invite* (now: invite website not live) | WhatsApp / Text message / Copy, no QR code; the message says to copy the link and paste it in FloodReady > Centres > Family > Join |
| 112.1b | Same, built with `INVITE_SITE_LIVE=true` | QR code above the buttons; the message says "Tap to join" with the https link (`.../join/#code=...&v=...&key=...`) |
| 112.2 | New phone: Family > *Join with an invite link*, paste text that is not an invite | "Not a FloodReady family invite" under the field; nothing sent |
| 112.3 | Paste (or tap) a real invite | *Join a family*: family name and number of people (only the code is sent, never the key); *Who are you?* lists people without the app ("I am Ah Ma", picked first) and *Someone not on the list* |
| 112.4 | *Join Tan family* as Ah Ma | Her existing entry is linked (no second Ah Ma); the family key is saved; the Family page opens |
| 112.5 | Old link / phone already in another family / family full | One plain message each; no Join button |

### TP114 Choose location (test/choose_location_test.dart)
| ID | Steps | Expected |
|---|---|---|
| 114.1 | Location refused, saved areas Kg. Awat first > Home location icon | Distances from Kg. Awat; pop-up says "Phone location not available. Using your first saved area" |
| 114.2 | Home > location icon beside FloodReady > Change location > tap the map > Use this place | Pop-up says "Using the place you chose"; forecast, nearby stations and alerts use that place |
| 114.3 | With a chosen place: send a headcount, family check-in or SOS text | Only the phone's real position is sent; with no GPS the SOS text says the phone could not find the location |
| 114.4 | Restart the app; then More > Use my location automatically on | Chosen place kept after restart; switching on goes back to GPS and the chosen place is kept for later |
| 114.5 | Centres > location icon in the map's bottom-right corner > Change location | Same pop-up as Home; the button opens the location page |

### TP116 Alerts list (test/alerts_list_test.dart, flood_core test/alert_list_test.dart)
| ID | Steps | Expected |
|---|---|---|
| 116.1 | Alerts page with no saved order | Worst first; colour icon per row with the level key above the list |
| 116.2 | Swipe a row left > Cancel; swipe again > Remove | Pop-up both times; Cancel keeps the row, Remove hides it; phone notifications unchanged |
| 116.3 | Removed alert's river rises one level | It shows again |
| 116.4 | Press and hold a row, drag it up; pull to refresh | New order kept; a new alert appears on top |
| 116.5 | Show removed alerts | Hidden rows come back |
| 116.6 | More than 5 alerts | Top 5 shown with View all; View all lists every alert with the same actions |

### TP117 Reading detail (test/forecast_reason_test.dart, flood_core test/reading_history_test.dart)
| ID | Steps | Expected |
|---|---|---|
| 117.1 | Why the AI says this > help icon beside "Readings that mattered most" > Close | Pop-up explains the list (and the practice-data note); closes |
| 117.2 | Tap a river reading | Why it matters; last 3 hours chart with JPS lines; Danger, Warning, Alert and Normal heights |
| 117.3 | Tap an upstream reading | Chart and JPS levels for each upstream station |
| 117.4 | Tap a rain reading | Rain chart with MET rain class lines and the Light to Very heavy table |
| 117.5 | 2x text on a small phone | Reason page fits with no overflow |

## Manual checks on a real phone

| ID | Steps | Expected | Pass / fail |
|---|---|---|---|
| M1 | Prepare > Show with real fingerprint; then with wrong finger | Opens after real fingerprint; stays hidden after a failed one | |
| M2 | Close the app fully and reopen; Prepare | Details hidden again until checked | |
| M-INV1 | After web_invite/ is on GitHub Pages and the app is built with `INVITE_SITE_LIVE=true`: send an invite by WhatsApp, tap it on a phone with the app | The app opens on *Join a family* (no browser) | |
| M-INV2 | Same link on a phone without the app | The invite page: "Open in FloodReady" and "Copy invite"; nothing loads from other sites | |
| M-INV3 | Scan the QR code with the phone camera | Same as M-INV1 | |
| M-SEC1 | Update from the old app without uninstalling it (same signing key) | The family, household details and emergency contact are still there | |
| M-SEC2 | Tap "We're coming" on the slowest phone you have | It is sent after a short wait. Note the seconds | |
| M-SEC3 | Remove a person from the family, then open the old invite link on their phone | The old link is refused, and a new invite link works | |
| M-SEC4 | Staff pages, leave the phone for 15 minutes, then return | The lock page shows, and the fingerprint or PIN opens it | |
| M-SEC5 | Website online, passkeys on in Supabase: sign in with the password, tap *Use fingerprint next time*, close the app, open Staff sign-in | One touch signs in | |
| M-SEC6 | A station at Alert or above: tap the share icon, put a second phone in airplane mode, scan the QR code with its camera | The app opens and shows the warning as real, with its level | |
| M-SEC7 | Open the same QR code more than 3 hours after the reading | The app says that the warning is out of date | |
| M-SEC8 | More > Delete my data > confirm | The app is like new, and the rest of the family is still on their phones | |
| M-LOC1 | One phone and one emulator with the same live APK. Create a family on the phone, then paste its invite link on the emulator under Family > *Join with an invite link* | Both people are on the family list | |
| M-LOC2 | Set a place on the emulator. On both, allow location, turn on *Share my location* and choose the other person, then open *View family map* | Each map shows the other person's pin within about a minute | |
| M-LOC3 | Turn sharing off on one device | Its pin disappears from the other map within about a minute | |
| M-JKR1 | Home > *Ongoing floods* when the JKR logger has not run for over 24 hours | Warning icon with the last check time, and no "No floods" message | |
| M3 | Phone with no screen lock; lock turned on | Set-up message explains Settings > Security | |
| M4 | TalkBack on: swipe through Home and the menu | Each tab read as "Home, selected", etc.; risk word and icon read; SOS read with its hint | |
| M5 | Station detail > Share status > WhatsApp | WhatsApp opens with the status text, then pick a chat | |
| M6 | Centres > Directions | Google Maps opens with the route to the centre | |
| M7 | SOS hold 2 s (use a test phone with no SIM, or cancel before connecting) | Dialer shows 999 | |
| M8 | SOS > Text my location | SMS app opens with number and map link | |
| M9 | Text size Large, phone font size largest | No text cut off on Home, Prepare, Centres, More | |
| M10 | High contrast on | All text readable outdoors in sunlight | |
| M11 | Turn on "Remove animations" in Android settings | Menu highlight and step pages change without sliding | |
| M12 | Airplane mode, reopen app; tap Open in Google Maps | Sample data still shows; Google Maps opens (it may say it is offline) | |
| M13 | Run with SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in secrets.json (README Round 6) > Centres > Show route | Real road line on the street map; steps match the road | |
| M14 | Street map | Tiles load; "© OpenStreetMap contributors" visible and opens the copyright page | |
| M15 | Read aloud in English, Malay and 中文 | Each speaks in its language; if a voice is missing, the message shows | |
| M16 | First launch: allow location; then deny in phone settings and reopen | Real distances; then the notice that distances use your first saved area | |
| M17 | Live build: More > Notify me from > Turn on phone notifications > Allow | Note says notifications are on; Supabase table device_tokens has one row | |
| M18 | Station page > Alert me at a river level > pick the level the river is already above; close the app; wait up to 30 min | A phone notification arrives with the station, the level and your alert level | |
| M19 | Turn notifications off for the app in phone settings, reopen More > Notify me from | Note says notifications are blocked and how to turn them on | |
| M20 | Staff accounts: a Coordinator for KLANG signs in (SQL or staff screens later) | Sees only KLANG centres, depots, stock and headcounts | |
| M21 | Live build, first launch | Asked once to allow notifications; More > Notify me from shows Warning | |
| M22 | Show route online; airplane mode; reopen the route | Same route shows with "No internet: showing the route saved…" | |
| M24 | Emergency numbers > Choose from contacts | Phone's contact list opens; the number tapped is saved | |
| M25 | Tell this centre we're coming > Send > Arrived; Supabase headcounts | One row with the needs and status "arrived" | |
| M26 | Fresh install > Allow location > "Only this time"; close the app fully; reopen | Only Android's pop-up shows again (no FloodReady screen) | |
| M27 | Fresh install > "Don't allow" twice on Android's pop-up; reopen | No pop-up; Centres button opens the app's permission page | |
| M28 | Allow with "Approximate" (Android 12+) | App still works; nearest station from the rough position | |
| M29 | Home > Weather; pinch, drag, switch region, tap Refresh | Radar picture loads with MET's time on it; zoom and drag work; Refresh shows the newest time | |
| M31 | Home > Weather > Next 3 hours on mobile data | Animation loads (about 8 MB) and plays from "Observed" to "Nowcast" times; pinch zoom works | |
| M32 | Home > Weather in your own town, then Next 3 hours | Each opens zoomed in with your town near the middle; pinching out shows the whole picture | |
| M33 | Note the time on the picture; wait 20 min with the page open; then tap Refresh, and also close and reopen Weather | Picture stays the same while open; Refresh and reopening both show a newer MET time | |
| M30 | Largest text size > Home > Weather | Region buttons stay readable; picture still fits on screen | |
| M35 | Live build, after `flood_news.sql` and the first run of *Log flood news*: Home > Ongoing floods; tap a headline | News reports section with "Not confirmed"; the article opens in the browser | |
| M34 | Fresh install > Allow location > pick "Approximate"; then Home > location icon > Change location > choose a place > Centres > Show route | Approximate gives distances close to the real ones; the route starts at the chosen place and the step list does not move with GPS | |

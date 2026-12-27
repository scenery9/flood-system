# River stations without an AI forecast

Checked on 28 December 2026 with the live JPS readings and the archive from 16 November to 26 December.

JPS sets flood levels for 229 river stations in Selangor and Melaka. The AI covers 170 of them, and 59 are left out. The daily job `logger/jps_logger/station_list.py` now updates the list by itself, so this page is a record of 28 December.

| Reason | Stations |
|---|---|
| JPS sends no river reading | 43 |
| The sensor looks stuck | 8 |
| The JPS flood levels are in the wrong order | 5 |
| Too few readings so far | 2 |
| The usual water level is already above Alert | 1 |

The app shows a grey "No AI forecast here" badge for the 16 stations that send readings, and the station page gives a short reason. The reasons are in `ml/stations_not_covered.json`, which the daily job writes.

## How the list updates itself
The job runs once a day after the JPS readings are archived. It looks at the last 14 finished days.

| Situation | Action |
|---|---|
| A left-out station has 300 readings, its level moves by 5 cm or more, and its flood levels are in order and above its usual level | Add it |
| A listed station has fewer than 100 readings, or its sensor is stuck | Remove it |
| A listed station has gaps but at least 100 readings | Keep it |
| A listed station stays above Alert for a long time | Keep it, because this can be a real flood |
| More than 10 stations would be removed in one day | Change nothing and show a warning on GitHub |

The three main Klang stations are never removed. Each change is its own commit with the station names.

## Stations that send readings

### The sensor looks stuck
At least 90% of the readings since 12 December stayed within 5 mm, so the AI has nothing to learn from.

| Station | Reading |
|---|---|
| TANJUNG MALIM (F2) (`BHSL0001`) | 36.149 m |
| BATANG KALI (F2) (`BHSL0006`) | 32.300 m |
| KG. TIMAH (F2) (`BHSL0007`) | 17.888 m |
| KG. SG. BUAYA (F2) (`BHSL0009`) | 13.745 m |
| HOSPITAL JHEOA (F2) (`BGBK0023`) | 98.300 m |
| JAM. MUHIBBAH (F2) (`BSBM0003`) | 23.053 m |
| JETI PARIT BARU BAROH (F2) (`BSBM0013`) | 0.817 m |
| JAMBATAN SEMPADAN SABAK BERNAM/TELUK INTAN (F2) (`BSBM0004`) | 2.801 m |

The Sabak Bernam sensor is stuck at 2.80 m, which is above its Warning level of 2.5 m, so its Warning label may be false.

### The JPS flood levels are in the wrong order
The levels must rise from Normal to Danger. Otherwise the AI cannot tell how close the river is to a flood.

| Station | Problem |
|---|---|
| Sg. Melaka Di Pantai Belimbing (`0290141WL`) | Normal (5.0 m) is above Alert (3.5 m) |
| Pintu Air Durian Tunggal D/S (`029022WL`) | Normal and Alert are both 3.0 m |
| RS JELUTONG (F2) (`BPTL0051`) | Normal (27.16 m) is above Danger (25 m) |
| KG. LEMBAH JAYA UTARA AMPANG (F2) (`BHLT0062`) | Warning (64.5 m) is above Danger (64 m) |
| TTDI GROVE (F2) (`BHLT0055`) | Normal (36.58 m) is above Danger (36.45 m) |

### Too few readings so far
A station needs at least 300 archived readings. These two can be added once they have enough.

| Station | Readings by 26 December |
|---|---|
| TAMAN MELAWATI (`BGBK0045L`) | 194 |
| Lencongan Sg. Malim di Klebang Besar U/S (`2222402`) | 127 |

### The usual water level is already above Alert
PINTU AIR IJOK (`BKSL0024L`) usually sits at 3.45 m, but its Alert level is 3.1 m. The flood levels or the sensor height may be wrong.

## Stations with no river reading
At the time of the check, JPS gave no usable river level for these 43 stations. The app already shows them as having no recent data.

- AMPANG PECAH (F2) (`BHSL0003`)
- BATU 12 HULU LANGAT (F2) (`BHLT0041`)
- BATU 15 (F2) (`BHLT0004`)
- BUKIT LANCONG FAZLI (F2) (`LANC1234`)
- EMPANGAN KLANG GATE D/S (F2) (`BGBK0038`)
- EMPANGAN LANGAT D/S (F2) (`BHLT0061`)
- EMPANGAN SEMENYIH D/S (F2) (`BHLT0014`)
- EMPANGAN SG. SELANGOR D/S (F2) (`BHSL0034`)
- EMPANGAN SG. TINGGI D/S (F2) (`BHSL0033`)
- IBU AMPANGAN SG. BERNAM D/S (F2) (`BSBM0002`)
- JALAN HARAPAN SG. PENCHALA DAMANSARA INTAN (F2) (`BPTL0059`)
- JAMBATAN SKC (F2) (`BHSL0030`)
- JLN. B27, COUNTRY HOMES (`BGBK0042L`)
- KG. BARU SEPANG JAYA (`0001505`)
- KG. DELEK (`BKLG0028L`)
- KG. DELEK (F2) (`BKLG0029`)
- KG. JAWA (F2) (`BKLG0008`)
- KG. JAWA, KLANG (`BKLG0007L`)
- KG. KLANANG JUGRA (F2) (`BKLT0003`)
- KG. KUALA PAJAM BERANANG (F2) (`BHLT0008`)
- KG. MELAYU SUBANG (F2) (`BPTL0016`)
- KG. PAYA LEBAR (`BHLT0065L`)
- KG. SALAK TINGGI (F2) (`BSPG0007`)
- KG. SG. KEMBONG BANGI (`BHLT0064L`)
- KG. SG. RINCHING (F2) (`BHLT0007`)
- P/A KG. SG. KANDIS (`BKLG0051L`)
- PEJABAT POS BANTING (F2) (`BKLT0002`)
- PERKUBURAN TAMAN MEDAN (F2) (`BPTL0031`)
- RANTAU PANJANG (F2) (`BKSL0007`)
- RAWANG TIN (F2) (`BGBK0018`)
- REM KTM SUNGAI BULOH (F2) (`BPTL0060`)
- SALURAN MASUK EMPANGAN BATU (F2) (`BGBK0020`)
- SERENDAH (F2) (`BHSL0010`)
- SG. BULOH DI JAMBATAN PERSIARAN DAUNAN WORLWIDE (`0001601`)
- SG. LUI (F2) (`BHLT0002`)
- SRI AMAN (F2) (`BKSL0004`)
- Sg. Batang Tampin Di Tanjung Rimau (`0290271WL`)
- TAMAN KAYU ARA INDAH (F2) (`BPTL0040`)
- TAMAN MAYANG (F2) (`BPTL0007`)
- TELUK PENYAMUN JETI (F2) (`BKSL0003`)
- TMN. SRI MUDA (F2) (`BKLG0002`)
- ULU YAM (`BHSL0005L`)
- ULU YAM (F2) (`BHSL0005`)

## Covered stations that lose their forecast for a while
A covered station still needs a river reading from the last 3 hours, plus the change over 1 hour and 3 hours. When JPS leaves gaps, the forecast is missing until enough readings return. Puchong Drop (`BPTL0004L`) is an example.

Sg. Duyong di Bukit Katil (`0300061WL`) is not counted above, because it sends river readings but JPS gives it no flood levels.

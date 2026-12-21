// Tests durations.sql on PGlite: how long a river is at its level, and how long it rains. Run with npm test
import { makeDb, harness } from './_db.mjs';

const db = await makeDb('durations.sql');
const { as, check, done } = harness(db);
const ago = (min) => `now() - interval '${min} minutes'`;
const levels = (code, rows) => rows.map(([m, v]) => `('${code}', ${ago(m)}, ${v})`).join(', ');

await db.exec(`
  insert into public.jps_stations (station_code, name, wl_normal, wl_alert, wl_warning, wl_danger) values
    ('D1', 'Danger steady', 1, 3, 4, 5), ('D2', 'Short dip', 1, 3, 4, 5), ('D3', 'Long dip', 1, 3, 4, 5),
    ('D4', 'Gap', 1, 3, 4, 5), ('D5', 'Always high', 1, 3, 4, 5), ('N1', 'Normal', 1, 3, 4, 5),
    ('R1', 'Raining', null, null, null, null), ('R2', 'Dry now', null, null, null, null),
    ('R3', 'Dry long', null, null, null, null);
  -- D1: below Danger until 5 h ago, Danger since
  insert into public.jps_river_levels values ${levels('D1', [[600, 4.5], [330, 4.8], [300, 5.1], [240, 5.2], [180, 5.3], [120, 5.3], [60, 5.2], [15, 5.2]])};
  -- D2: Danger since 5 h ago with a 30-minute dip, which does not restart the clock
  insert into public.jps_river_levels values ${levels('D2', [[600, 4.5], [300, 5.1], [240, 5.1], [180, 5.1], [120, 4.9], [105, 4.95], [90, 5.1], [45, 5.2], [15, 5.2]])};
  -- D3: a 2-hour dip, so the clock restarts after it
  insert into public.jps_river_levels values ${levels('D3', [[600, 4.5], [300, 5.1], [240, 4.9], [180, 4.9], [120, 5.1], [60, 5.1], [15, 5.2]])};
  -- D4: Danger since 5 h ago, but 3 hours of readings are missing
  insert into public.jps_river_levels values ${levels('D4', [[600, 4.5], [300, 5.1], [270, 5.1], [90, 5.2], [15, 5.2]])};
  -- D5: above Alert in every stored reading
  insert into public.jps_river_levels values ${levels('D5', [[900, 3.5], [600, 3.6], [15, 3.4]])};
  insert into public.jps_river_levels values ${levels('N1', [[600, 2.5], [15, 2.0]])};
  -- R1: dry, then rain every 15 minutes for 3 hours
  insert into public.jps_rainfall (station_code, observed_at, hourly_mm) values
    ('R1', ${ago(240)}, 0), ('R1', ${ago(195)}, 0),
    ${[180, 165, 150, 135, 120, 105, 90, 75, 60, 45, 30, 15].map((m) => `('R1', ${ago(m)}, ${m === 135 ? 12 : 5})`).join(', ')};
  -- R2: rain stopped about 2 hours ago; R3: last rain 2 days ago
  insert into public.jps_rainfall (station_code, observed_at, hourly_mm) values
    ('R2', ${ago(180)}, 8), ('R2', ${ago(120)}, 3), ('R2', ${ago(60)}, 0), ('R2', ${ago(15)}, 0),
    ('R3', ${ago(2880)}, 4), ('R3', ${ago(15)}, 0);
`);

const rows = Object.fromEntries((await as('anon', null, `
  select station_code, extract(epoch from now() - level_since) / 60 as level_min, level_since_at_least,
         extract(epoch from now() - rain_since) / 60 as rain_min, rain_since_at_least, rain_spell_mm,
         extract(epoch from now() - last_rain_at) / 60 as dry_min
  from public.jps_latest`)).rows.map((r) => [r.station_code, r]));
const near = (a, b) => a != null && Math.abs(Number(a) - b) < 1;

check('Danger for 5 hours', near(rows.D1.level_min, 300) && rows.D1.level_since_at_least === false, rows.D1);
check('a 30-minute dip does not restart the clock', near(rows.D2.level_min, 300) && !rows.D2.level_since_at_least, rows.D2);
check('a 2-hour dip restarts the clock', near(rows.D3.level_min, 120) && !rows.D3.level_since_at_least, rows.D3);
check('missing readings make it "at least"', near(rows.D4.level_min, 300) && rows.D4.level_since_at_least === true, rows.D4);
check('high in all stored data: oldest reading, "at least"', near(rows.D5.level_min, 900) && rows.D5.level_since_at_least === true, rows.D5);
check('below Alert: no time worked out', rows.N1.level_min == null, rows.N1);
check('raining for 3 hours', near(rows.R1.rain_min, 180) && rows.R1.rain_since_at_least === false, rows.R1);
// Clock hours keep their last reading: 5 mm in each of the 4 hours touched
check('rain so far adds the last reading of each clock hour', Number(rows.R1.rain_spell_mm) >= 15 && Number(rows.R1.rain_spell_mm) <= 27, rows.R1);
check('raining: no "last rain" time', rows.R1.dry_min == null, rows.R1);
check('dry now: last rain 2 hours ago', near(rows.R2.dry_min, 120) && rows.R2.rain_min == null, rows.R2);
check('dry for more than 24 hours: nothing shown', rows.R3.dry_min == null && rows.R3.rain_min == null, rows.R3);
done();

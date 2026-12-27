// Tests flood_status.sql on PGlite. Run with npm test
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';

const db = new PGlite();
await db.exec(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated;
  grant usage on schema public to service_role;
`);
for (const f of ['schema.sql', 'readings.sql', 'jkr.sql', 'flood_events.sql', 'flood_status.sql', 'flood_status.sql']) {
  await db.exec(readFileSync(new URL(`../${f}`, import.meta.url), 'utf8')); // twice, to check it is safe to rerun
}

async function as(role, sql) {
  await db.exec(`set role ${role};`);
  try {
    return { rows: (await db.query(sql)).rows };
  } catch (e) {
    return { error: e.message };
  } finally {
    await db.exec('reset role;');
  }
}
let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  ok ? pass++ : fail++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `  ${JSON.stringify(detail)}`}`);
}
const ago = (d) => `now() - interval '${d} days'`;

await db.exec(`
  insert into public.jps_stations (station_code, name, has_river_level, wl_alert, wl_warning, wl_danger) values
    ('S1', 'Sungai Satu', true, 3, 4, 5), ('S2', 'Sungai Dua', true, 3, 4, 5), ('S6', 'Sungai Enam', true, 3, 4, 5);
  -- S1: Danger 19 days ago, Warning 13 and 7 days ago (never 8 quiet days in between), normal now
  insert into public.jps_river_levels values
    ('S1', ${ago(19)}, 5.2), ('S1', ${ago(13)}, 4.3), ('S1', ${ago(10)}, 2.5), ('S1', ${ago(7)}, 4.1), ('S1', ${ago(1)}, 2.4);
  -- S2: Danger 15 days ago, normal since
  insert into public.jps_river_levels values ('S2', ${ago(15)}, 5.6), ('S2', ${ago(14)}, 3.5), ('S2', ${ago(2)}, 2.0);
  -- S6: high 29 and 25 days ago (4 days apart), then quiet, then high again 10 days ago (a new flood)
  insert into public.jps_river_levels values
    ('S6', ${ago(29)}, 4.5), ('S6', ${ago(25)}, 4.2), ('S6', ${ago(20)}, 2.0), ('S6', ${ago(10)}, 4.8);
  insert into public.jkr_incident (incident_id, type, type_ms, occurred_at, lat, lon, state, district, route_name, status, situation, updated_at, last_seen_at) values
    (1, 'Flood', 'Banjir', ${ago(20)}, 2.80, 101.60, 'Selangor', 'Kuala Langat', 'JALAN A', 'In Progress', 'Water Receding', ${ago(1)}, now()),
    (2, 'Flood', 'Banjir', ${ago(20)}, 2.90, 101.70, 'Selangor', 'Kuala Langat', 'JALAN B', 'In Progress', 'Water Receding', ${ago(1)}, now()),
    (3, 'Flood', 'Banjir', ${ago(2)},  3.00, 101.50, 'Selangor', 'Klang', 'JALAN C', 'In Progress', 'Water Rising', ${ago(2)}, ${ago(1)}),
    (4, 'Flood', 'Banjir', ${ago(2)},  3.10, 101.50, 'Selangor', 'Klang', 'JALAN D', 'Completed', 'Water Receding', ${ago(0.5)}, now()),
    (5, 'Flood', 'Banjir', ${ago(3)},  3.20, 101.50, 'Selangor', 'Petaling', 'JALAN E', 'In Progress', 'Water Rising', ${ago(3)}, now()),
    (6, 'Flood', 'Banjir', ${ago(30)}, 3.30, 101.50, 'Selangor', 'Petaling', 'JALAN F', 'In Progress', 'Water Rising', ${ago(30)}, now()),
    (8, 'Flood', 'Banjir', ${ago(2)}, 6.10, 102.20, 'Kelantan', 'Kota Bharu', 'JALAN H', 'In Progress', 'Water Rising', ${ago(2)}, now()),
    (7, 'Landslide', 'Tanah Runtuh', ${ago(2)}, 3.40, 101.50, 'Selangor', 'Petaling', 'JALAN G', 'In Progress', null, ${ago(2)}, now());
  insert into public.jkr_incident_gauges (incident_id, seen_at, kind, rank, station_code, station_name, distance_km, level_m, alert_m, warning_m, danger_m) values
    (1, ${ago(19)}, 'river', 1, 'S1', 'Sungai Satu', 2.1, 5.2, 3, 4, 5),
    (2, ${ago(15)}, 'river', 1, 'S2', 'Sungai Dua', 4.0, 5.9, 3, 4, 5),
    (6, ${ago(29)}, 'river', 1, 'S6', 'Sungai Enam', 1.0, 4.5, 3, 4, 5);
`);

// FS1 the run log: the logger writes, everyone reads, the public cannot write
let r = await as('service_role', `insert into public.jkr_run select max(last_seen_at), 6 from public.jkr_incident`);
check('the logger records a run that read the whole list', !r.error, r);
r = await as('anon', `select count(*)::int as n from public.jkr_run`);
check('anyone can read the runs', r.rows?.[0]?.n === 1, r);
r = await as('anon', `insert into public.jkr_run values (now() + interval '1 hour', 1)`);
check('the public cannot add runs', !!r.error, r);

r = await as('anon', `select spot_id::int as id, status, settled_reason,
  extract(epoch from now() - rivers_fell_at) / 86400 as fell_days,
  extract(epoch from now() - settled_at) / 86400 as settled_days, rivers
  from public.jkr_flood_event order by spot_id`);
check('anyone can read the flood events', !r.error && r.rows?.length > 0, r);
const ev = Object.fromEntries((r.rows ?? []).map((x) => [x.id, x]));
const near = (a, b) => Math.abs(a - b) < 0.01;

// FS2 the 8-day river rule
check('rivers back at Alert or lower for 7 days: still ongoing',
  ev[1]?.status === 'ongoing' && near(ev[1]?.fell_days, 7), ev[1]);
check('rivers back at Alert or lower for 15 days: settled 8 days after they fell',
  ev[2]?.status === 'settled' && ev[2]?.settled_reason === 'rivers_normal_8_days' && near(ev[2]?.settled_days, 7), ev[2]);
check('a river rising again within 8 days restarts the clock; a later flood does not reopen it',
  ev[6]?.status === 'settled' && near(ev[6]?.settled_days, 17), ev[6]);
check('no river nearby: ongoing for 8 days from the report', ev[5]?.status === 'ongoing' && near(ev[5]?.fell_days, 3), ev[5]);

// FS3 JKR's own signals
check('taken down by JKR (missing from a later run that worked): settled',
  ev[3]?.status === 'settled' && ev[3]?.settled_reason === 'jkr_removed' && near(ev[3]?.settled_days, 1), ev[3]);
check('marked Completed by JKR: settled', ev[4]?.status === 'settled' && ev[4]?.settled_reason === 'jkr_completed', ev[4]);
check('a landslide is not a flood event', !ev[7], Object.keys(ev));
check('a flood outside Selangor and Melaka is kept for training but not shown in the app', !ev[8], Object.keys(ev));

// FS4 nearby rivers with their highest level during the flood
const s2 = ev[2]?.rivers?.[0];
check('the river list has the station, its lines, the peak while flooding and the latest level',
  s2?.station_code === 'S2' && s2?.danger_m === 5 && s2?.peak_m === 5.9 && s2?.latest_m === 2.0, s2);
const s6 = ev[6]?.rivers?.[0];
check('the peak stops at the settle time (a later flood is not counted)', s6?.peak_m === 4.5, s6);

// FS5 no runs recorded yet (before this file was set up): nothing counts as taken down
await db.exec(`delete from public.jkr_run`);
r = await as('anon', `select status from public.jkr_flood_event where spot_id = 3`);
check('without a recorded run a missing incident is not treated as taken down', r.rows?.[0]?.status === 'ongoing', r);

console.log(`\n${pass} passed, ${fail} failed`);
if (fail) process.exit(1);

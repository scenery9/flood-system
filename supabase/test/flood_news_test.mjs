// Tests flood_news.sql on PGlite. Run with npm test
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';

const db = new PGlite();
await db.exec(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as $$ select null::uuid $$;
  grant usage on schema auth to anon, authenticated;
  grant usage on schema public to service_role;
`);
for (const f of ['schema.sql', 'readings.sql', 'jkr.sql', 'flood_events.sql', 'flood_status.sql', 'flood_news.sql', 'flood_news.sql']) {
  await db.exec(readFileSync(new URL(`../${f}`, import.meta.url), 'utf8')); // flood_news twice, to check it is safe to rerun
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
const row = (o = {}) => {
  const r = { url: 'https://site.my/a', title: 'Banjir di Meru', site: 'site.my', published_at: '2026-12-28T10:00:00Z', place: 'Meru',
    state: 'Selangor', station_code: 'S1', station_name: 'Pekan Meru', distance_km: 0.3, ...o };
  return `insert into public.news_reports (${Object.keys(r)}) values (${Object.values(r).map((v) => `'${v}'`)})`;
};

let r = await as('service_role', row());
check('the logger can add Selangor news', !r.error, r);
r = await as('service_role', row({ url: 'https://site.my/m', state: 'Melaka' }));
check('the logger can add Melaka news', !r.error, r);
for (const state of ['Kelantan', 'Terengganu', 'Pahang', 'Johor']) {
  r = await as('service_role', row({ url: `https://site.my/${state}`, state }));
  check(`news from ${state} is refused`, /state_check/.test(r.error ?? ''), r);
}
for (const [name, bad] of [['a link that is not https', { url: 'http://site.my/b' }], ['a script link', { url: 'javascript:alert(1)' }],
  ['a place over 5 km away', { url: 'https://site.my/c', distance_km: 6 }]]) {
  r = await as('service_role', row(bad));
  check(`${name} is refused`, /violates check/.test(r.error ?? ''), r);
}
for (const who of ['anon', 'authenticated']) {
  r = await as(who, 'select url from public.news_reports');
  check(`${who} can read the news`, r.rows?.length === 2, r);
  for (const sql of [row({ url: 'https://site.my/x' }), "update public.news_reports set title = 'changed'", 'delete from public.news_reports',
    "insert into public.news_run values (1, now())"]) {
    r = await as(who, sql);
    check(`${who} cannot run ${sql.slice(0, 32)}`, /permission denied/.test(r.error ?? ''), r);
  }
}

await db.exec(`
  insert into public.jkr_incident (incident_id, type, type_ms, occurred_at, lat, lon, state, district, status, updated_at, last_seen_at) values
    (1, 'Flood', 'Banjir', now(), 3.0, 101.5, 'Selangor', 'Klang', 'In Progress', now(), now()),
    (2, 'Flood', 'Banjir', now(), 6.1, 102.2, 'Kelantan', 'Kota Bharu', 'In Progress', now(), now());
  insert into public.jkr_incident_gauges (incident_id, seen_at, kind, rank, station_code, station_name) values
    (1, now(), 'river', 1, 'A', 'Sungai A'), (2, now(), 'river', 1, 'B', 'Sungai B');
`);
r = await as('anon', 'select state from public.jkr_incident');
check('app users read Selangor and Melaka JKR reports only', r.rows?.length === 1 && r.rows[0].state === 'Selangor', r);
r = await as('anon', 'select incident_id from public.jkr_incident_gauges');
check('and only their gauges', r.rows?.length === 1 && Number(r.rows[0].incident_id) === 1, r);
r = await as('anon', 'select state from public.jkr_flood_event');
check("the app's flood list still works", r.rows?.length === 1, r);
r = await as('service_role', 'select state from public.jkr_incident');
check('the logger still reads every state', r.rows?.length === 2, r);

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);

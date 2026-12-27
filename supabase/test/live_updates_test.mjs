// Tests live_updates.sql on PGlite. Run with npm test
import { makeDb, harness, U, q } from './_db.mjs';

const db = await makeDb('live_updates.sql');
const { pub, as, check, done } = harness(db);
const one = (r) => r.rows?.[0] && Object.values(r.rows[0])[0];
const [ADMIN, FIELD, COORD_S, ALICE] = [1, 2, 3, 4].map(U);
const RP = U(100), RP_S = U(101), HALL = U(200), FAR = U(201), RICE = U(300);
await db.exec(`
  insert into auth.users select ('00000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid from generate_series(1, 9) g;
  insert into public.resource_points (id, name, lat, lon, district) values
    ('${RP}', 'Depot Klang', 3.04, 101.45, 'KLANG'), ('${RP_S}', 'Depot Sepang', 2.7, 101.7, 'SEPANG');
  insert into public.staff_profiles (id, full_name, username, role, assigned_district, assigned_resource_point_id, active) values
    ('${ADMIN}', 'Admin', 'admin', 'super_admin', null, null, true),
    ('${FIELD}', 'Field', 'field', 'field_officer', null, '${RP}', true),
    ('${COORD_S}', 'Coord S', 'coords', 'coordinator', 'SEPANG', null, true);
  insert into public.evacuation_points (id, code, name, lat, lon, capacity, occupancy, district, resource_point_id, capacity_estimated) values
    ('${HALL}', 'PPS-HALL', 'Dewan A', 3.040, 101.450, 200, 10, 'KLANG', '${RP}', true),
    ('${FAR}', null, 'Far Hall', 2.7, 101.7, 500, 0, 'SEPANG', '${RP_S}', false);
  insert into public.inventory_items (id, resource_point_id, name, quantity, supply_kind) values ('${RICE}', '${RP}', 'Rice', 10, 'rice');
`);
const signals = async () => Number(one(await as('anon', null, 'select count(*) from public.centre_changes')));
const signalled = async (f) => { const n = await signals(); const r = await f(); return [await signals() > n, r]; };
const hall = async () => (await as('anon', null, `select capacity, occupancy, is_open, capacity_estimated from public.evacuation_points where id = '${HALL}'`)).rows[0];

console.log('LU1 a change to a centre or a headcount sends a signal the public can read');
for (const set of ['is_open = false', 'is_open = true', 'occupancy = 12']) {
  const [sent, r] = await signalled(() => pub(FIELD, `update public.evacuation_points set ${set} where id = '${HALL}'`));
  check(set, sent && r.count === 1, r);
}
let [sent, r] = await signalled(() => pub(ALICE, `select public.submit_headcount(${q({ total: 3, centre_id: HALL })})`));
check('a family on the way', sent && !r.error, r);
[sent, r] = await signalled(() => pub(ADMIN, `update public.inventory_items set quantity = 11 where id = '${RICE}'`));
check('stock sends no signal, because the public must not see supplies', !sent && r.count === 1, r);
const cols = await db.query(`select column_name from information_schema.columns where table_name = 'centre_changes' order by 1`);
check('the signal holds only a number and a time', cols.rows.map((c) => c.column_name).join() === 'at,id');
for (const [role, id] of [['anon', null], ['authenticated', ALICE]]) {
  r = await as(role, id, 'insert into public.centre_changes default values');
  check(`${role} cannot send a signal`, !!r.error, r);
}
r = await db.query(`select tablename from pg_publication_tables where pubname = 'supabase_realtime'`);
check('only the signal table is sent live', r.rows.length === 1 && r.rows[0].tablename === 'centre_changes', r.rows);

console.log('LU2 capacity');
r = await pub(ADMIN, `update public.evacuation_points set capacity = 300, capacity_estimated = false where id = '${HALL}'`);
check('an admin changes the capacity of a centre from the file', r.count === 1 && (await hall()).capacity === 300, r);
r = await pub(FIELD, `update public.evacuation_points set capacity = 400 where id = '${HALL}'`);
check('a field officer cannot', !!r.error && (await hall()).capacity === 300, r);
r = await pub(COORD_S, `update public.evacuation_points set capacity = 400 where id = '${HALL}'`);
check('a coordinator of another district cannot', r.count === 0 && (await hall()).capacity === 300, r);
r = await pub(ADMIN, `update public.evacuation_points set name = 'New' where id = '${HALL}'`);
check('the name still comes from the file', /centres.csv/.test(r.error ?? ''), r);
r = await as('service_role', null, `update public.evacuation_points set name = 'Dewan A1', capacity = 200, capacity_estimated = true where code = 'PPS-HALL'`);
check('the file loader keeps the staff number', r.count === 1 && (await hall()).capacity === 300 && !(await hall()).capacity_estimated, r);
r = await pub(ADMIN, `update public.evacuation_points set capacity = 5 where id = '${HALL}'`);
check('capacity cannot go below the people inside', !!r.error, r);

const far = async () => (await as('anon', null, `select lat, location_checked from public.evacuation_points where id = '${FAR}'`)).rows[0];
await db.exec(`update public.evacuation_points set location_checked = false where id = '${FAR}'`);
r = await pub(COORD_S, `update public.evacuation_points set lat = 2.71, location_checked = true where id = '${FAR}'`);
check('a coordinator sets the map pin of a centre added in the app', r.count === 1 && (await far()).lat === 2.71 && (await far()).location_checked, r);
r = await pub(ADMIN, `update public.evacuation_points set lat = 3.05 where id = '${HALL}'`);
check('the pin of a centre from the file cannot be moved', /centres.csv/.test(r.error ?? ''), r);

console.log('LU3 undo a check-in');
const confirm = (who, s, n = null) => pub(who, `select public.confirm_headcount('${ALICE}', '${s}', ${n})`);
const undo = (who, s, n = 0) => pub(who, `select public.undo_confirm_headcount('${ALICE}', '${s}', ${n})`);
const fam = async () => (await db.query(`select status, arrived_people from public.headcounts where household_id = '${ALICE}'`)).rows[0];
await confirm(FIELD, 'arrived');
check('checked in: 12 becomes 15', (await hall()).occupancy === 15);
r = await undo(ADMIN, 'on_the_way');
check('another staff member cannot undo it', !!r.error && (await hall()).occupancy === 15, r);
r = await undo(ALICE, 'on_the_way');
check('the public cannot undo it', /Staff only/.test(r.error ?? ''), r);
r = await undo(FIELD, 'on_the_way');
check('undone: back to 12 and on the way', !r.error && (await hall()).occupancy === 12 && (await fam()).status === 'on_the_way', r);
await confirm(FIELD, 'arrived');
await confirm(FIELD, 'left');
r = await undo(FIELD, 'arrived', 3);
check('a check-out is undone too', !r.error && (await hall()).occupancy === 15 && (await fam()).arrived_people === 3, r);

console.log('LU4 moving stock');
const move = (who, item, to, n) => pub(who, `select public.transfer_stock('${item}', '${to}', ${n})`);
const qty = async (rp) => Number((await db.query(`select coalesce(sum(quantity), 0) as n from public.inventory_items where resource_point_id = '${rp}'`)).rows[0].n);
r = await move(ADMIN, RICE, RP_S, 4);
const landed = one(r);
check('4 of 11 moved', await qty(RP) === 7 && await qty(RP_S) === 4, r);
r = await move(ADMIN, RICE, RP_S, 99);
check('more than there is: nothing moves', !!r.error && await qty(RP) === 7 && await qty(RP_S) === 4, r);
r = await move(FIELD, RICE, RP_S, 1);
check('a field officer cannot move to another store, and loses nothing', !!r.error && await qty(RP) === 7, r);
r = await move(ALICE, RICE, RP_S, 1);
check('the public cannot move stock', !!r.error && await qty(RP) === 7, r);
r = await move(ADMIN, landed, RP, 4);
check('moving back joins the first line', one(r) === RICE && await qty(RP) === 11 && await qty(RP_S) === 0, r);
done();

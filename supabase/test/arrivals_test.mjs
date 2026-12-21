// Tests arrivals.sql on PGlite. Run with npm test
import { makeDb, harness, U, q } from './_db.mjs';

const db = await makeDb('arrivals.sql');
const { pub, as, check, done } = harness(db);
const one = (r) => r.rows?.[0] && Object.values(r.rows[0])[0];

const [ADMIN, FIELD, OTHER_COORD, ALICE, BOB, CAROL] = [1, 2, 3, 4, 5, 6].map(U);
const RP = U(100), RP_S = U(101), HALL = U(200), FAR = U(201);
await db.exec(`
  insert into auth.users select ('00000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid from generate_series(1, 9) g;
  insert into public.resource_points (id, name, lat, lon, district) values
    ('${RP}', 'Depot Klang', 3.04, 101.45, 'KLANG'), ('${RP_S}', 'Depot Sepang', 2.7, 101.7, 'SEPANG');
  insert into public.staff_profiles (id, full_name, username, role, assigned_district, assigned_resource_point_id, active) values
    ('${ADMIN}', 'Admin', 'admin', 'super_admin', null, null, true),
    ('${FIELD}', 'Field', 'field', 'field_officer', null, '${RP}', true),
    ('${OTHER_COORD}', 'Coord S', 'coords', 'coordinator', 'SEPANG', null, true);
  insert into public.evacuation_points (id, name, lat, lon, capacity, occupancy, district, resource_point_id) values
    ('${HALL}', 'Dewan A', 3.040, 101.450, 200, 0, 'KLANG', '${RP}'),
    ('${FAR}', 'Far Hall', 2.7, 101.7, 500, 0, 'SEPANG', '${RP_S}');
`);
const send = (who, total, extra = {}) =>
  pub(who, `select public.submit_headcount(${q({ total, centre_id: HALL, ...extra })}) as j`);
const confirm = (who, fam, status, people = null) =>
  pub(who, `select public.confirm_headcount('${fam}', '${status}', ${people ?? 'null'}) as j`);
const expected = async () =>
  Number((await as('anon', null, `select people from public.centre_expected where centre_id = '${HALL}'`)).rows?.[0]?.people ?? 0);
const occupancy = async () => (await db.query(`select occupancy from public.evacuation_points where id = '${HALL}'`)).rows[0].occupancy;
const row = async (fam) => (await db.query(`select status, arrived_people, expires_at from public.headcounts where household_id = '${fam}'`)).rows[0];
const hoursLeft = (r) => (new Date(r.expires_at) - Date.now()) / 3600e3;

console.log('AR1 a family on the way holds places for 6 hours');
let r = await send(ALICE, 3);
check('sent', one(r)?.status === 'on_the_way', r);
check('the public sees 3 people on the way: 0/200 becomes 3/200', await expected() === 3 && await occupancy() === 0);
check('held for 6 hours', Math.abs(hoursLeft(await row(ALICE)) - 6) < 0.02, await row(ALICE));
await db.exec(`alter table public.headcounts disable trigger headcounts_before_write;
  update public.headcounts set expires_at = now() - interval '1 minute' where household_id = '${ALICE}';
  alter table public.headcounts enable trigger headcounts_before_write;`);
check('after the hold runs out the places are given back', await expected() === 0);
r = await send(ALICE, 3);
check('sending again holds them again', await expected() === 3, r);

console.log('AR2 families cannot check themselves in');
r = await pub(ALICE, `select public.set_headcount_status('arrived') as j`);
check('"Arrived" from the phone keeps them on the way', one(r)?.status === 'on_the_way' && await occupancy() === 0, r);
r = await send(BOB, 2, { status: 'arrived' });
check('sending with status arrived is also kept on the way', one(r)?.status === 'on_the_way', r);
r = await pub(ALICE, `update public.headcounts set arrived_people = 50 where household_id = '${ALICE}' returning arrived_people`);
check('the phone cannot set how many arrived', r.rows?.[0]?.arrived_people === 0, r);
check('Alice 3 + Bob 2 on the way', await expected() === 5);

console.log('AR3 staff check a family in');
r = await confirm(FIELD, ALICE, 'arrived');
check('field officer of that centre checks all 3 in', one(r)?.status === 'arrived' && one(r).arrived_people === 3, r);
check('they move from held into occupancy (not counted twice)', await occupancy() === 3 && await expected() === 2);
check('checked-in rows last 30 days for the supply lists', hoursLeft(await row(ALICE)) > 24 * 29.9, await row(ALICE));
r = await confirm(FIELD, ALICE, 'arrived', 4);
check('the number can be corrected (4 actually came)', one(r)?.arrived_people === 4 && await occupancy() === 4, r);
r = await send(ALICE, 5);
check('the family editing its count stays checked in, with the staff number', one(r)?.status === 'arrived' && (await row(ALICE)).arrived_people === 4, r);
r = await pub(ALICE, `select public.set_headcount_status('left') as j`);
check('the family cannot check itself out', one(r)?.status === 'arrived' && await occupancy() === 4, r);

console.log('AR4 staff check people out');
r = await confirm(FIELD, ALICE, 'left', 1);
check('1 of 4 leaves: 3 still checked in', one(r)?.status === 'arrived' && one(r).arrived_people === 3 && await occupancy() === 3, r);
r = await confirm(FIELD, ALICE, 'left', 9);
check('more than are there is refused', /between 1 and 3/.test(r.error ?? ''), r);
r = await confirm(FIELD, ALICE, 'left');
check('the rest leave', one(r)?.status === 'left' && await occupancy() === 0, r);
r = await confirm(FIELD, ALICE, 'arrived');
check('a family that left cannot be checked in again without sending again', /already left/.test(r.error ?? ''), r);
r = await confirm(FIELD, BOB, 'left');
check('"not coming" frees Bob\'s held places, occupancy unchanged', one(r)?.status === 'left' && await expected() === 0 && await occupancy() === 0, r);

console.log('AR5 who may confirm, and capacity');
await send(CAROL, 4);
r = await confirm(CAROL, CAROL, 'arrived');
check('a family cannot call it', /Staff only/.test(r.error ?? ''), r);
r = await confirm(OTHER_COORD, CAROL, 'arrived');
check('staff from another district cannot', /not going to a centre in your area/.test(r.error ?? ''), r);
r = await confirm(ADMIN, CAROL, 'swim');
check('unknown status refused', /arrived or left/.test(r.error ?? ''), r);
await db.exec(`update public.evacuation_points set occupancy = 198 where id = '${HALL}'`);
r = await confirm(ADMIN, CAROL, 'arrived');
check('over capacity refused with places left', /Only 2 places left at Dewan A/.test(r.error ?? ''), r);
r = await confirm(ADMIN, CAROL, 'arrived', 2);
check('but 2 of them can be checked in', one(r)?.arrived_people === 2 && await occupancy() === 200, r);

console.log('AR6 the public sees totals only');
await db.exec(`update public.evacuation_points set occupancy = 0 where id = '${HALL}'`);
r = await as('anon', null, `select count(*)::int as n from public.centre_expected`);
check('the public reads totals only', r.rows?.[0]?.n === 0, r);
r = await as('anon', null, `select * from public.headcounts`);
check('but not the households', !!r.error || r.rows.length === 0, r);

console.log('AR7 supplies are planned for everyone registered; checked-in shown too');
const plan = async () => {
  const r = await pub(FIELD, `select plan_people, checked_in, required::float as blankets from public.shelter_supply_demand where resource_point_id = '${RP}' and kind = 'blanket'`);
  return r.rows?.[0] ?? { plan_people: 0, checked_in: 0, blankets: 0, error: r.error };
};
let p = await plan();
check('registered 4, 2 checked in: plan for 4', p.plan_people === 4 && p.checked_in === 2 && p.blankets === 4, p);
await send(ALICE, 3);
await db.exec(`alter table public.headcounts disable trigger headcounts_before_write;
  update public.headcounts set expires_at = now() - interval '1 hour' where household_id = '${ALICE}';
  alter table public.headcounts enable trigger headcounts_before_write;`);
p = await plan();
check('a late family is still planned for (may still turn up)', p.plan_people === 7 && p.checked_in === 2, p);
await db.exec(`update public.evacuation_points set occupancy = 0 where id = '${HALL}'`);
await confirm(FIELD, ALICE, 'arrived', 5);
p = await plan();
check('more came than registered: plan for the number counted in', p.plan_people === 9 && p.checked_in === 7, p);
await confirm(FIELD, ALICE, 'left');
p = await plan();
check('families who left are no longer planned for', p.plan_people === 4, p);

done();

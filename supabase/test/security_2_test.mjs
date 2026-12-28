// Tests security_2.sql and staff_changes.sql on PGlite. Run with npm test
import { createHash } from 'node:crypto';
import { makeDb, harness, U, q } from './_db.mjs';

const db = await makeDb('staff_changes.sql');
const { pub, as, check, done } = harness(db);
const one = (r) => r.rows?.[0] && Object.values(r.rows[0])[0];
const [ADMIN, FIELD, ALICE, BEN, CARA] = [1, 2, 10, 11, 12].map(U);
const FAKES = [20, 21, 22, 23].map(U);
const RP = U(100), HALL = U(200), RICE = U(300);
await db.exec(`
  insert into auth.users select ('00000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid from generate_series(1, 40) g;
  insert into public.resource_points (id, name, lat, lon, district) values ('${RP}', 'Depot Klang', 3.04, 101.45, 'KLANG');
  insert into public.staff_profiles (id, full_name, username, role, assigned_resource_point_id, phone) values
    ('${ADMIN}', 'Admin', 'admin', 'super_admin', null, '0123456789'), ('${FIELD}', 'Field', 'field', 'field_officer', '${RP}', null);
  insert into public.evacuation_points (id, name, lat, lon, capacity, district, resource_point_id) values
    ('${HALL}', 'Dewan A', 3.04, 101.45, 100, 'KLANG', '${RP}');
  insert into public.inventory_items (id, resource_point_id, name, quantity) values ('${RICE}', '${RP}', 'Rice', 10);
`);

// Solves the puzzle the slow way, like the phone does
const solve = ({ parameters: p }) => {
  for (let n = 0; n < 2000; n++) {
    const c = Buffer.alloc(4); c.writeUInt32BE(n);
    let k = Buffer.concat([Buffer.from(p.salt, 'hex'), Buffer.from(p.nonce, 'hex'), c]);
    for (let i = 0; i < p.cost; i++) k = createHash('sha256').update(k).digest();
    if (k.toString('hex').startsWith(p.keyPrefix)) return { n, robot: { nonce: p.nonce, answer: k.toString('hex') } };
  }
};
const robot = async (u) => solve(one(await pub(u, 'select public.robot_puzzle()'))).robot;
const send = async (u, p, fn = 'submit_headcount') => pub(u, `select public.${fn}(${q({ ...p, robot: await robot(u) })})`);
const expected = async () => (await as('anon', null, `select people from public.centre_expected where centre_id = '${HALL}'`)).rows?.[0]?.people;

console.log('SE1 the hidden robot check');
let puzzle = one(await pub(ALICE, 'select public.robot_puzzle()'));
let solved = solve(puzzle);
check('the puzzle can be solved, and takes 500 to 1000 tries', solved && solved.n >= 500 && solved.n <= 1000, solved);
const four = { total: 4, centre_id: HALL };
let r = await pub(ALICE, `select public.submit_headcount(${q(four)})`);
check('no answer is refused', /safety check/.test(r.error ?? ''), r);
r = await pub(ALICE, `select public.submit_headcount(${q({ ...four, robot: { ...solved.robot, answer: 'ab'.repeat(32) } })})`);
check('a wrong answer is refused', /safety check/.test(r.error ?? ''), r);
r = await pub(BEN, `select public.submit_headcount(${q({ ...four, robot: solved.robot })})`);
check("another phone's answer is refused", /safety check/.test(r.error ?? ''), r);
r = await pub(ALICE, `select public.submit_headcount(${q({ ...four, robot: solved.robot })})`);
check('the right answer is accepted', !r.error && one(r).total === 4, r);
check('a normal centre is not marked crowded', one(r)?.crowded === false, r);
r = await pub(ALICE, `select public.submit_headcount(${q({ ...four, robot: solved.robot })})`);
check('the same answer does not work twice', /safety check/.test(r.error ?? ''), r);
const late = await robot(ALICE);
await db.exec(`update private.robot_puzzles set expires_at = now() - interval '1 second'`);
r = await pub(ALICE, `select public.submit_headcount(${q({ ...four, robot: late })})`);
check('an expired answer is refused', /safety check/.test(r.error ?? ''), r);
r = await pub(ALICE, `select public.submit_family_headcount(${q({ extra_people: 2 })})`);
check('the family form needs it too', /safety check/.test(r.error ?? ''), r);
r = await pub(BEN, `insert into public.headcounts (total) values (3)`);
check('a phone cannot write the row itself', /permission denied/.test(r.error ?? ''), r);
r = await pub(ALICE, `update public.headcounts set total = 30 where household_id = '${ALICE}'`);
check('or change it', /permission denied/.test(r.error ?? ''), r);
r = await pub(ALICE, `select private.submit_headcount(${q(four)})`);
check('or call the old function', /permission denied/.test(r.error ?? ''), r);
r = await pub(ALICE, `select answer from private.robot_puzzles`);
check('or read the answers', /permission denied/.test(r.error ?? ''), r);
r = await as('anon', null, `select public.robot_puzzle()`);
check('no puzzle without a session', !!r.error, r);
r = await pub(ALICE, `select public.set_headcount_status('left')`);
check('"not coming" still works', one(r)?.status === 'left', r);
r = await pub(BEN, `select public.set_headcount_status('left')`);
check('and only for your own headcount', !!r.error, r);
await pub(ALICE, 'select public.remove_headcount()');
check('removing it still works', one(await pub(ALICE, 'select public.my_headcount()')) === null);

console.log('SE2 fake sign-ups cannot fill a centre');
for (const f of FAKES) r = await send(f, { total: 30, centre_id: HALL });
check('4 accounts send 120 people to a 100-place hall', !r.error, r);
check('the public count stops at half of the free places', await expected() === 50, await expected());
check('they are told the centre is crowded', one(r)?.crowded === true, r);
r = await pub(ALICE, `select public.create_family_group(${q({ display_name: 'Alice', age_category: 'adult' })})`);
const me = one(r).me, oldCode = one(r).invite_code;
r = await send(ALICE, { member_ids: [me], extra_people: 3, centre_id: HALL }, 'submit_family_headcount');
check('a real family of 4 still gets the centre', one(r)?.headcount?.centre_id === HALL, r);
check('with the crowded flag', one(r)?.headcount?.crowded === true, r);
r = await pub(FIELD, `select sum(total)::int from public.headcounts where evacuation_point_id = '${HALL}' and status = 'on_the_way'`);
check('staff still see the real number', one(r) === 124, r);
await db.exec(`update public.evacuation_points set occupancy = 98 where id = '${HALL}'`);
r = await pub(ALICE, `select public.allocate_family_shelter(3.04, 101.45)`);
check('a hall full of checked-in people stays full', one(r)?.centre_id === null, r);
await db.exec(`update public.evacuation_points set occupancy = 0 where id = '${HALL}'`);
r = await pub(ALICE, `select public.allocate_family_shelter(3.04, 101.45)`);
check('and opens again when they leave', one(r)?.centre_id === HALL, r);

console.log('SE3 a removed person cannot come back with the old link');
const join = (u, code, name) => pub(u, `select public.join_family_group(${q({ code, display_name: name, age_category: 'adult' })})`);
r = await join(BEN, oldCode, 'Ben');
const ben = one(r).me;
r = await pub(ALICE, `select public.remove_family_member('${ben}')`);
const fam = one(r);
check('removing makes a new invite code', fam.invite_code !== oldCode && fam.members.length === 1, r);
check('the family key stays, so nobody needs a new link', fam.key_version === 1, r);
r = await join(BEN, oldCode, 'Ben');
check('the old link is refused', /not valid/.test(r.error ?? ''), r);
r = await join(CARA, fam.invite_code, 'Cara');
check('the new link works', one(r)?.members?.length === 2, r);

console.log('SE4 delete my data');
await pub(FIELD, `select public.confirm_headcount('${ALICE}', 'arrived', 4)`);
r = await pub(ALICE, 'select public.delete_my_data()');
check('not while checked in at a centre', /check you out/.test(r.error ?? ''), r);
await pub(FIELD, `select public.confirm_headcount('${ALICE}', 'left')`);
r = await pub(ALICE, 'select public.delete_my_data()');
check('the person who made the family can delete everything', !r.error, r);
const left = await db.query(`select (select count(*) from auth.users where id = '${ALICE}')::int as u,
  (select count(*) from public.headcounts where household_id = '${ALICE}')::int as h,
  (select count(*) from public.family_members where display_name = 'Alice')::int as m`);
check('nothing of theirs is left', Object.values(left.rows[0]).every((n) => n === 0), left.rows);
r = await pub(CARA, 'select public.my_family()');
check('the family stays, and the next person is the admin', one(r)?.members?.length === 1 && one(r).members[0].role === 'admin', r);
r = await pub(ADMIN, 'select public.delete_my_data()');
check('staff accounts are not deleted this way', /Super Admin/.test(r.error ?? ''), r);
r = await as('anon', null, 'select public.delete_my_data()');
check('needs a session', !!r.error, r);

console.log('SE5 staff change record');
const log = async (u = ADMIN) => pub(u, 'select username, what, action, row_id, changes from public.staff_changes order by id');
await pub(FIELD, `update public.evacuation_points set occupancy = 12 where id = '${HALL}'`);
let last = (await log()).rows.at(-1);
check('who, what, before and after', last.username === 'field' && last.what === 'evacuation_points' && last.row_id === HALL
  && JSON.stringify(last.changes) === '{"occupancy":[0,12]}', last);
await pub(FIELD, `update public.inventory_items set quantity = 7 where id = '${RICE}'`);
last = (await log()).rows.at(-1);
check('stock', last.what === 'inventory_items' && last.changes.quantity[1] === 7, last);
await pub(FIELD, `select public.confirm_headcount('${FAKES[0]}', 'arrived', 5)`);
last = (await log()).rows.filter((x) => x.what === 'headcounts').at(-1);
check('a check-in, with no health details', last?.action === 'update'
  && Object.keys(last.changes).every((k) => ['status', 'arrived_people'].includes(k)), last);
const n = (await log()).rows.length;
await send(CARA, { total: 2, centre_id: HALL });
check('families are not recorded', (await log()).rows.length === n);
await pub(ADMIN, `update public.staff_profiles set active = false, phone = '0199999999' where id = '${FIELD}'`);
last = (await log()).rows.at(-1);
check('a staff account, without the phone number', last.what === 'staff_profiles' && JSON.stringify(last.changes) === '{"active":[true,false]}', last);
await db.exec(`update public.staff_profiles set active = true where id = '${FIELD}'`);
last = (await log()).rows.at(-1);
check('a change made in the dashboard', last.username === 'dashboard', last);
check('a field officer cannot read it', (await log(FIELD)).rows?.length === 0);
check('the public cannot read it', !!(await as('anon', null, 'select * from public.staff_changes')).error);
for (const [role, id] of [['authenticated', ADMIN], ['service_role', null], ['postgres', null]]) {
  for (const sql of ['delete from public.staff_changes', `update public.staff_changes set username = 'x'`]) {
    r = await as(role, id, sql);
    check(`${role} cannot ${sql.split(' ')[0]}`, !!r.error, r);
  }
}
done();

// Tests input_safety.sql on PGlite: typed text with hidden or script characters is refused. Run with npm test
import { makeDb, harness, U, q } from './_db.mjs';

const db = await makeDb('input_safety.sql');
const { pub, as, check, done } = harness(db);

const [ALICE, BOB, CAROL] = [1, 2, 3].map(U);
const RP = U(100), EV = U(200);
await db.exec(`
  insert into auth.users select ('00000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid from generate_series(1, 5) g;
  insert into public.resource_points (id, name, lat, lon, district) values ('${RP}', 'Depot', 3.04, 101.45, 'KLANG');
  insert into public.evacuation_points (id, name, lat, lon, capacity, occupancy, district, resource_point_id) values
    ('${EV}', 'Hall', 3.041, 101.451, 50, 0, 'KLANG', '${RP}');
`);
const fam = (name) => q({ name: 'Tan family', display_name: name, age_category: 'adult' });
const hc = (text) => q({ total: 1, needs: ['other'], other_need: text, centre_id: EV, status: 'on_the_way' });

console.log('SAFE1 the checker');
let r = await as('postgres', null, `select public.is_safe_text('Mak Cik Siti, 70 (asthma) 陈') as a,
  public.is_safe_text('<script>x</script>') as b, public.is_safe_text(E'Ali\\nBad') as c,
  public.is_safe_text(E'Ali\\u202Eevil') as d, public.is_safe_text(null) as e`);
const v = r.rows?.[0] ?? {};
check('plain names in any language pass', v.a === true, r);
check('< > is refused', v.b === false, r);
check('a hidden line break is refused', v.c === false, r);
check('a text-direction trick is refused', v.d === false, r);
check('empty (null) passes', v.e === true, r);

console.log('SAFE2 family names');
r = await pub(ALICE, `select public.create_family_group(${fam('Siti binti Ali')})`);
check('a normal name is saved', !r.error, r);
r = await pub(BOB, `select public.create_family_group(${fam('<img src=x onerror=alert(1)>')})`);
check('a script-like name is refused', /safe|Please use/.test(r.error ?? ""), r);

console.log('SAFE3 headcount free text (checked before it is encrypted)');
r = await pub(ALICE, `select public.submit_headcount(${hc('insulin cold box')})`);
check('normal text is saved', !r.error, r);
r = await pub(CAROL, `select public.submit_headcount(${hc('<script>alert(1)</script>')})`);
check('script-like text is refused', /safe|Please use/.test(r.error ?? ""), r);

console.log('SAFE4 staff-typed names');
r = await as('postgres', null, `insert into public.evacuation_points (name, lat, lon, capacity, occupancy, district, resource_point_id)
  values ('${'x'.repeat(81)}', 3, 101, 10, 0, 'KLANG', '${RP}')`);
check('a centre name over 80 letters is refused', /safe|Please use/.test(r.error ?? ""), r);
r = await as('postgres', null, `insert into public.inventory_items (resource_point_id, name, quantity) values ('${RP}', E'Rice\\u0007', 1)`);
check('an item name with a hidden character is refused', /safe|Please use/.test(r.error ?? ""), r);

done();

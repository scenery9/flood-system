-- Security round 2. Run after live_updates.sql, on the same day phones get the new app,
-- because older app versions cannot send "We're coming" after this.

-- Limit on unconfirmed places --------------------------------------------------------------

-- Families on the way can take up at most half of the free places, so fake sign-ups cannot fill a centre
create function private.counted_holds(p_capacity integer, p_occupancy integer, p_held bigint) returns integer
language sql immutable set search_path = ''
as $$ select least(coalesce(p_held, 0), greatest(p_capacity - p_occupancy, 0) / 2)::integer $$;

create or replace view public.centre_expected as
  select e.id as centre_id,
         private.counted_holds(e.capacity, e.occupancy, sum(h.total)) as people
  from public.headcounts h
  join public.evacuation_points e on e.id = h.evacuation_point_id
  where h.status = 'on_the_way' and h.expires_at > now()
  group by e.id;

-- True when more people are on the way than the limit counts
create function public.centre_crowded(p_centre uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((
    select sum(h.total) > private.counted_holds(e.capacity, e.occupancy, sum(h.total))
    from public.headcounts h
    join public.evacuation_points e on e.id = h.evacuation_point_id
    where e.id = p_centre and h.status = 'on_the_way' and h.expires_at > now()
    group by e.id), false)
$$;
revoke execute on function public.centre_crowded(uuid) from public;
grant execute on function public.centre_crowded(uuid) to authenticated;

-- Same as relief_supplies.sql plus "crowded"
create or replace function public.headcount_json(p_household uuid) returns json
language sql stable security invoker set search_path = ''
as $$
  select json_build_object(
    'total', h.total, 'babies', h.babies, 'children', h.children, 'adults', h.adults,
    'elderly', h.elderly, 'reduced_mobility', h.reduced_mobility, 'pets', h.pets,
    'daily_medicine', h.daily_medicine, 'power_machine', h.power_machine,
    'needs', to_json(h.needs), 'other_need', coalesce(public.headcount_other_need(h.household_id), ''),
    'status', h.status, 'updated_at', h.updated_at, 'expires_at', h.expires_at,
    'centre_id', h.evacuation_point_id, 'centre_name', e.name,
    'pad_users', h.pad_users,
    'crowded', h.status = 'on_the_way' and public.centre_crowded(h.evacuation_point_id))
  from public.headcounts h
  left join public.evacuation_points e on e.id = h.evacuation_point_id
  where h.household_id = p_household
$$;

-- Same as family.sql plus "crowded"
create or replace function private.family_headcount_json(p_group uuid) returns json
language sql stable security definer set search_path = ''
as $$
  select json_build_object(
    'household_id', h.household_id,
    'registered_by', (select m.display_name from public.family_members m
                      where m.group_id = p_group and m.user_id = h.registered_by_user_id),
    'registered_by_me', h.registered_by_user_id = (select auth.uid()),
    'total', h.total, 'babies', h.babies, 'children', h.children, 'adults', h.adults,
    'elderly', h.elderly, 'reduced_mobility', h.reduced_mobility, 'pets', h.pets,
    'members', coalesce((select json_agg(json_build_object('id', m.id, 'name', m.display_name) order by m.created_at)
                         from public.family_members m where m.id = any (h.selected_member_ids)), '[]'::json),
    'extra_people', h.total - cardinality(h.selected_member_ids),
    'common_sickness', h.common_sickness_summary,
    'status', h.status, 'updated_at', h.updated_at, 'expires_at', h.expires_at,
    'centre_id', h.evacuation_point_id, 'centre_name', e.name, 'allocation_note', h.allocation_note,
    'crowded', h.status = 'on_the_way' and public.centre_crowded(h.evacuation_point_id))
  from public.headcounts h
  left join public.evacuation_points e on e.id = h.evacuation_point_id
  where h.family_group_id = p_group and h.status in ('on_the_way', 'arrived') and h.expires_at > now()
$$;

-- Same as shelter.sql, but places on the way are counted with the limit above
create or replace function public.assign_family_centre(p_household uuid, p_preferred uuid,
    p_lat double precision, p_lon double precision) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  h public.headcounts;
  o_lat double precision := p_lat;
  o_lon double precision := p_lon;
  best record;
  pref record;
  why text := '';
  r record;
begin
    -- One allocation at a time, so capacity counts cannot go stale
  perform pg_advisory_xact_lock(hashtext('floodready:shelter_allocation'));
  select * into h from public.headcounts where household_id = p_household;
  if h.household_id is null then return null; end if;

  if o_lat is null or o_lon is null then
    select lat, lon into o_lat, o_lon from public.evacuation_points where id = p_preferred;
  end if;
  if o_lat is null or o_lon is null then
    update public.headcounts set evacuation_point_id = null,
      allocation_note = 'No location: choose a centre or allow location'
    where household_id = p_household;
    return null;
  end if;

  create temp table if not exists pg_temp.alloc (
    id uuid, name text, dist double precision, occupied integer, capacity integer, load_after double precision,
    fits boolean, ramp_ok boolean, pets_ok boolean, hazard double precision, cost double precision
  ) on commit drop;
  delete from pg_temp.alloc;
  insert into pg_temp.alloc
  select e.id, e.name, d.km, o.occupied, e.capacity,
         (o.occupied + h.total)::double precision / e.capacity,
         o.occupied + h.total <= e.capacity,
         h.reduced_mobility = 0 or e.has_wheelchair_ramp,
         h.pets = 0 or e.pet_friendly,
         z.hazard,
         0.5 * least(d.km / 50, 1) + 0.3 * (o.occupied + h.total)::double precision / e.capacity
           + 0.2 * z.hazard + case when h.pets > 0 and not e.pet_friendly then 0.15 else 0 end
  from public.evacuation_points e
  cross join lateral (select private.km(o_lat, o_lon, e.lat, e.lon) as km) d
  cross join lateral (select e.occupancy + private.counted_holds(e.capacity, e.occupancy, (
      select sum(x.total) from public.headcounts x
      where x.evacuation_point_id = e.id and x.status = 'on_the_way' and x.expires_at > now()
        and x.household_id <> p_household)) as occupied) o
  cross join lateral (select private.centre_hazard(e.lat, e.lon) as hazard) z
  where e.is_open and e.location_checked and d.km <= 150;

  select * into best from pg_temp.alloc
  where fits and ramp_ok
  order by (load_after > 0.9), cost, dist
  limit 1;
  select * into pref from pg_temp.alloc where id = p_preferred;

  if best.id is null then
    update public.headcounts set evacuation_point_id = null,
      allocation_note = format('No open centre within 150 km has space for %s people%s', h.total,
        case when h.reduced_mobility > 0 then ' with wheelchair access' else '' end)
    where household_id = p_household;
    return null;
  end if;

  if pref.id is not null and pref.fits and pref.ramp_ok and pref.load_after <= 0.9 then
    best := pref;
    why := format('Your choice: %s (%s km)', pref.name, round(pref.dist::numeric, 1));
  else
    why := format('Assigned to %s (%s km)', best.name, round(best.dist::numeric, 1));
    for r in select * from pg_temp.alloc
             where id <> best.id and (dist < best.dist or id = p_preferred)
             order by dist limit 3 loop
      why := why || format('. %s: %s', r.name, case
        when not r.fits then format('full (%s of %s places taken)', r.occupied, r.capacity)
        when not r.ramp_ok then 'no wheelchair ramp'
        when r.load_after > 0.9 then format('would be %s%% full', round(r.load_after * 100))
        when r.hazard > 0 then 'river near it is above normal'
        when not r.pets_ok then 'does not take pets'
        else 'busier or farther overall' end);
    end loop;
    if h.reduced_mobility > 0 then why := why || format('. %s has wheelchair ramp access', best.name); end if;
  end if;

  update public.headcounts set evacuation_point_id = best.id, allocation_note = left(why, 500)
  where household_id = p_household;
  return best.id;
end $$;

-- Hidden robot check -----------------------------------------------------------------------

-- An ALTCHA v2 puzzle (github.com/altcha-org/altcha). The phone must try 500 to 1000 numbers to find ours.
create table private.robot_puzzles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  nonce text not null,
  answer text not null,
  expires_at timestamptz not null default now() + interval '10 minutes'
);
-- No rules, so only the functions below can read it
alter table private.robot_puzzles enable row level security;

create function public.robot_puzzle() returns json
language plpgsql security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  cost constant integer := 1000;
  nonce bytea := extensions.gen_random_bytes(16);
  salt bytea := extensions.gen_random_bytes(16);
  secret integer := 500 + (('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint % 501)::integer;
  k bytea;
begin
  if me is null then raise exception 'Sign in first'; end if;
  k := salt || nonce || decode(lpad(to_hex(secret), 8, '0'), 'hex');
  for i in 1..cost loop k := sha256(k); end loop;
  insert into private.robot_puzzles as r (user_id, nonce, answer)
  values (me, encode(nonce, 'hex'), encode(k, 'hex'))
  on conflict (user_id) do update set nonce = excluded.nonce, answer = excluded.answer, expires_at = excluded.expires_at;
  return json_build_object('parameters', json_build_object(
    'algorithm', 'SHA-256', 'nonce', encode(nonce, 'hex'), 'salt', encode(salt, 'hex'),
    'cost', cost, 'keyLength', 32, 'keyPrefix', left(encode(k, 'hex'), 32)));
end $$;

-- Each answer works once
create function private.check_robot(p jsonb) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  delete from private.robot_puzzles
  where user_id = auth.uid() and expires_at > now() and nonce = p->>'nonce' and answer = p->>'answer';
  if not found then
    raise exception 'The safety check did not finish. Update the app if this happens again';
  end if;
end $$;

-- The old functions move out of reach, and the new ones ask for the puzzle answer first
alter function public.submit_headcount(jsonb) set schema private;
alter function public.submit_family_headcount(jsonb) set schema private;
revoke execute on function private.submit_headcount(jsonb), private.submit_family_headcount(jsonb) from authenticated;

create function public.submit_headcount(p jsonb) returns json
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.check_robot(p->'robot');
  return private.submit_headcount(p);
end $$;

create function public.submit_family_headcount(p jsonb) returns json
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.check_robot(p->'robot');
  return private.submit_family_headcount(p);
end $$;

-- Without this, a modified app could write the row itself and skip the puzzle
alter function public.set_headcount_status(text) security definer;
revoke insert, update on public.headcounts from authenticated;

-- Removed family members ---------------------------------------------------------------------

-- Also makes a new invite code, so the old link cannot bring the person back
create or replace function public.remove_family_member(p_member uuid) returns json
language plpgsql security definer set search_path = ''
as $$
declare me public.family_members := private.require_admin();
begin
  if p_member = me.id then raise exception 'To leave the family, use Leave'; end if;
  delete from public.family_members where id = p_member and group_id = me.group_id;
  if not found then raise exception 'No such family member'; end if;
  perform private.forget_viewer(me.group_id, p_member);
  update public.family_groups set invite_code = private.new_invite_code() where id = me.group_id;
  return public.my_family();
end $$;

-- Delete my data -----------------------------------------------------------------------------

-- Deleting the person who made a family must not delete the family
alter table public.family_groups alter column created_by drop not null;
alter table public.family_groups drop constraint family_groups_created_by_fkey;
alter table public.family_groups add constraint family_groups_created_by_fkey
  foreign key (created_by) references auth.users (id) on delete set null;

create function public.delete_my_data() returns void
language plpgsql security definer set search_path = ''
as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'Sign in first'; end if;
  if exists (select 1 from public.staff_profiles where id = me) then
    raise exception 'Ask a Super Admin to close a staff account';
  end if;
  -- Staff still count these people as inside
  if exists (select 1 from public.headcounts where household_id = me and status = 'arrived' and expires_at > now()) then
    raise exception 'You are checked in at a relief centre. Ask the staff to check you out first';
  end if;
  if public.my_family_group_id() is not null then perform public.leave_family_group(); end if;
  delete from public.route_requests where user_id = me;
  -- Everything else goes with the account
  delete from auth.users where id = me;
end $$;

do $$
declare f text;
begin
  foreach f in array array['robot_puzzle()', 'submit_headcount(jsonb)', 'submit_family_headcount(jsonb)', 'delete_my_data()'] loop
    execute format('revoke execute on function public.%s from public', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
revoke execute on all functions in schema private from public;
-- The public view needs this one. It only does arithmetic.
grant usage on schema private to anon, authenticated;
grant execute on function private.counted_holds(integer, integer, bigint) to anon, authenticated;

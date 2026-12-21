-- "We're coming" holds places for 6 hours until staff check the family in. Run after relief_supplies.sql.
-- 6 hours is about 3x the 110-minute evacuation time in Suwanno et al. 2023 (doi:10.3390/su15076305).

alter table public.headcounts
  add column arrived_people integer not null default 0 check (arrived_people between 0 and 100),
  add column confirmed_by uuid references auth.users (id) on delete set null,
  add column confirmed_at timestamptz;

create or replace function public.headcounts_before_write() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare staff boolean := public.staff_covers_centre_id(new.evacuation_point_id);
begin
  new.updated_at := now();
  new.other_need := trim(new.other_need);
  if not ('other' = any (new.needs)) then
    new.other_need := '';
  end if;
  if tg_op = 'UPDATE' then
    new.household_id := old.household_id;
    new.submitted_at := old.submitted_at;
  end if;

    -- Only staff check families in or out
  if not staff then
    if tg_op = 'INSERT' then
      if new.status = 'arrived' then new.status := 'on_the_way'; end if;
      new.arrived_people := 0;
      new.confirmed_by := null;
      new.confirmed_at := null;
    else
      if new.status = 'arrived' and old.status <> 'arrived' then new.status := old.status; end if;
      if old.status = 'arrived' and old.expires_at > now() then new.status := 'arrived'; end if;
      new.arrived_people := old.arrived_people;
      new.confirmed_by := old.confirmed_by;
      new.confirmed_at := old.confirmed_at;
    end if;
  end if;

  new.expires_at := case new.status
    when 'on_the_way' then now() + interval '6 hours'
    when 'arrived' then case when tg_op = 'UPDATE' and old.status = 'arrived' and not staff
                             then old.expires_at else now() + interval '30 days' end
    else now() end;
  return new;
end $$;

-- Totals only, so the public app can show places held
create view public.centre_expected as
  select evacuation_point_id as centre_id, sum(total)::integer as people
  from public.headcounts
  where evacuation_point_id is not null and status = 'on_the_way' and expires_at > now()
  group by evacuation_point_id;
grant select on public.centre_expected to anon, authenticated;

-- 'arrived' checks the family in. 'left' checks them out, or marks them as not coming.
create function public.confirm_headcount(p_household uuid, p_status text, p_people integer default null)
returns json
language plpgsql security definer set search_path = ''
as $$
declare
  h public.headcounts;
  e public.evacuation_points;
  here integer;
  n integer;
begin
  if public.staff_role() is null then raise exception 'Staff only'; end if;
  if p_status not in ('arrived', 'left') then raise exception 'Choose arrived or left'; end if;
    -- Same lock as the shelter allocation
  perform pg_advisory_xact_lock(hashtext('floodready:shelter_allocation'));
  select * into h from public.headcounts where household_id = p_household for update;
  if h.household_id is null then raise exception 'No such headcount'; end if;
  if h.evacuation_point_id is null or not public.staff_covers_centre_id(h.evacuation_point_id) then
    raise exception 'This family is not going to a centre in your area';
  end if;
  if h.status = 'left' then raise exception 'This family has already left'; end if;
  select * into e from public.evacuation_points where id = h.evacuation_point_id for update;
  here := case when h.status = 'arrived' then h.arrived_people else 0 end;

  if p_status = 'arrived' then
    n := coalesce(p_people, h.total);
    if n not between 1 and 100 then raise exception 'People who came must be between 1 and 100'; end if;
    if e.occupancy - here + n > e.capacity then
      raise exception 'Only % places left at %', e.capacity - e.occupancy + here, e.name;
    end if;
    update public.headcounts set status = 'arrived', arrived_people = n,
      confirmed_by = (select auth.uid()), confirmed_at = now()
    where household_id = p_household;
    update public.evacuation_points set occupancy = e.occupancy - here + n where id = e.id;
  elsif h.status = 'on_the_way' then
    update public.headcounts set status = 'left', confirmed_by = (select auth.uid()), confirmed_at = now()
    where household_id = p_household;
  else
    n := coalesce(p_people, here);
    if n not between 1 and here then raise exception 'People who left must be between 1 and %', here; end if;
    update public.headcounts set status = case when n = here then 'left' else 'arrived' end,
      arrived_people = here - n, confirmed_by = (select auth.uid()), confirmed_at = now()
    where household_id = p_household;
    update public.evacuation_points set occupancy = greatest(e.occupancy - n, 0) where id = e.id;
  end if;

  return (select json_build_object('household_id', x.household_id, 'status', x.status, 'total', x.total,
                                   'arrived_people', x.arrived_people, 'expires_at', x.expires_at)
          from public.headcounts x where x.household_id = p_household);
end $$;
revoke execute on function public.confirm_headcount(uuid, text, integer) from public;
grant execute on function public.confirm_headcount(uuid, text, integer) to authenticated;

-- Plan supplies for every family not marked as left
drop view if exists public.shelter_supply_demand;
create view public.shelter_supply_demand with (security_invoker = on) as
with demand as (
  select e.resource_point_id,
         sum(case when h.status = 'arrived' then greatest(h.total, h.arrived_people) else h.total end) as people,
         sum(case when h.status = 'arrived' then h.arrived_people else 0 end) as checked_in,
         sum(h.babies) as babies, sum(h.elderly) as elderly,
         -- No age groups given, so count half
         sum(case when h.babies + h.children + h.adults + h.elderly = 0 then h.total * 0.5
                  when h.family_group_id is not null then (h.adults + h.elderly) * 0.5
                  else h.pad_users end) as pad_users,
         count(*) filter (where 'paracetamol' = any (h.needs)) as paracetamol_families,
         sum(h.reduced_mobility) as mobility,
         sum(coalesce((select sum(v::int) from jsonb_each_text(h.common_sickness_summary) as j(k, v)), 0)
             + case when 'cold_medicine' = any (h.needs) then 1 else 0 end) as sick
  from public.headcounts h
  join public.evacuation_points e on e.id = h.evacuation_point_id
    -- Late families still count, with a 30-day safety net
  where ((h.status = 'arrived' and h.expires_at > now())
         or (h.status = 'on_the_way' and h.updated_at > now() - interval '30 days'))
    and e.resource_point_id is not null
  group by e.resource_point_id
), need as (
  select d.resource_point_id, d.people, d.checked_in, k.kind, k.required, k.plan
  from demand d
  cross join lateral (values
    ('water', d.people * 3.0, 'all'), ('meal', d.people * 3.0, 'meal_packs'),
    ('rice', d.people * 0.35, 'cook'), ('canned', d.people * 1.0, 'cook'), ('noodles', d.people * 1.0, 'cook'),
    ('oil', d.people * 0.025, 'cook'), ('sugar', d.people * 0.02, 'cook'), ('biscuits', d.people * 1.0, 'all'),
    ('porridge', d.elderly * 2.0, 'all'), ('milk_elderly', d.elderly * 1.0, 'all'),
    ('infant_cereal', d.babies * 2.0, 'all'), ('diapers', d.babies * 6.0, 'all'),
    ('blanket', d.people * 1.0, 'all'), ('mattress', d.people * 1.0, 'all'), ('toiletries', d.people * 1.0, 'all'),
    ('sanitary_pads', ceil(d.pad_users * 24.0), 'all'),
    ('wheelchair', d.mobility * 1.0, 'all'), ('first_aid', d.sick * 1.0, 'all'),
    ('paracetamol', d.paracetamol_families * 1.0, 'all')) as k(kind, required, plan)
), stock as (
  select resource_point_id, supply_kind, sum(quantity) as qty
  from public.inventory_items
  where supply_kind is not null and (expiry_date is null or expiry_date >= current_date)
  group by resource_point_id, supply_kind
)
select n.resource_point_id, r.name as resource_point, n.kind, n.required,
       coalesce(s.qty, 0) as in_stock, greatest(n.required - coalesce(s.qty, 0), 0) as deficit, n.plan,
       n.people::integer as plan_people, n.checked_in::integer as checked_in
from need n
join public.resource_points r on r.id = n.resource_point_id
left join stock s on s.resource_point_id = n.resource_point_id and s.supply_kind = n.kind;

grant select on public.shelter_supply_demand to authenticated;

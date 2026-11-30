-- =====================================================================
-- Relief centre supply list (same as flood_core ReliefSupplies), people who
-- need sanitary pads in the headcount, and the supplies-needed view.
-- How to use: Supabase dashboard -> SQL Editor -> paste this whole file -> Run.
-- Run it once, AFTER shelter.sql (and security.sql).
--
-- supply_kind is the flood_core supply id. Each item is backed by a
-- 2023-2026 flood or shelter study (DOIs in flood_core relief_supplies.dart
-- and docs/development-log.md Round 12).
-- Needed per resource point, for ONE day of daily items, from the people on
-- the way or arrived and not expired at the centres it supplies:
--   water          = people x 3 litres
--   meal (packs)   = people x 3                    plan 'meal_packs'
--   rice           = people x 0.35 kg              plan 'cook' (2,100 kcal, ~60% from rice)
--   canned         = people x 1 can                plan 'cook'
--   noodles        = people x 1 pack               plan 'cook'
--   oil            = people x 0.025 litre          plan 'cook'
--   sugar          = people x 0.02 kg              plan 'cook'
--   biscuits       = people x 1 pack
--   porridge       = elderly x 2 packs             milk_elderly = elderly x 1 sachet
--   infant_cereal  = babies x 2 sachets            diapers      = babies x 6
--   blanket, mattress, toiletries = people x 1
--   sanitary_pads  = 24 x people who need them (half of the people when the
--                    household gave no age groups; half of the adults and
--                    elderly for a family registration, which does not ask yet)
--   wheelchair     = people using one              first_aid    = each sickness reported
--   paracetamol    = 1 strip of 10 per family that asked for it (need 'paracetamol')
-- Other kinds (mat, tent, formula, ORS, ...) are stock only, with no target.
-- A centre either cooks or gets meal packs: read the rows whose plan is
-- 'all' plus the plan it uses.
-- =====================================================================

-- ---------- people who need sanitary pads ----------
-- At most the adults and older people. (An earlier draft of this file added
-- two other columns for this; they are removed.)
alter table public.headcounts drop constraint if exists headcounts_sex_adds_up;
alter table public.headcounts drop column if exists females, drop column if exists males;
alter table public.headcounts
  add column pad_users integer not null default 0 check (pad_users >= 0),
  add constraint headcounts_pads_within_adults check (pad_users <= adults + elderly);
-- An earlier draft of this file counted people with fever or flu; families now ask for paracetamol instead.
alter table public.headcounts drop column if exists fever_flu;

-- Families can ask for paracetamol in "We're coming".
alter table public.headcounts drop constraint if exists headcounts_needs_check;
alter table public.headcounts add constraint headcounts_needs_check
  check (needs <@ array['wheelchair', 'power', 'formula', 'diapers', 'cold_medicine', 'paracetamol', 'pet', 'other']::text[]);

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
    'pad_users', h.pad_users)
  from public.headcounts h
  left join public.evacuation_points e on e.id = h.evacuation_point_id
  where h.household_id = p_household
$$;

-- Same as household_groups.sql, now with the people who need pads. The age
-- groups add up to the total (0 = not given, older app versions).
create or replace function public.submit_headcount(p jsonb) returns json
language plpgsql security invoker set search_path = ''
as $$
declare
  me uuid := auth.uid();
  centre uuid := public.try_uuid(p->>'centre_id');
begin
  if me is null then raise exception 'Sign in first'; end if;
  if coalesce((p->>'babies')::int, 0) + coalesce((p->>'children')::int, 0) + coalesce((p->>'adults')::int, 0)
       + coalesce((p->>'elderly')::int, 0) not in (0, (p->>'total')::int) then
    raise exception 'Babies, children, adults and older people must add up to the people coming';
  end if;
  if centre is not null and not exists (select 1 from public.evacuation_points where id = centre) then
    centre := null;
  end if;
  if centre is null and p ? 'lat' and p ? 'lon' then
    centre := public.nearest_open_centre((p->>'lat')::double precision, (p->>'lon')::double precision);
  end if;
  insert into public.headcounts
    (household_id, evacuation_point_id, total, babies, children, adults, elderly, reduced_mobility,
     pets, daily_medicine, power_machine, needs, other_need, status, pad_users)
  values (
    me, centre, (p->>'total')::int, coalesce((p->>'babies')::int, 0), coalesce((p->>'children')::int, 0),
    coalesce((p->>'adults')::int, 0), coalesce((p->>'elderly')::int, 0),
    coalesce((p->>'reduced_mobility')::int, 0), coalesce((p->>'pets')::int, 0),
    coalesce((p->>'daily_medicine')::boolean, false), coalesce((p->>'power_machine')::boolean, false),
    coalesce(array(select jsonb_array_elements_text(p->'needs')), '{}'),
    coalesce(p->>'other_need', ''), coalesce(p->>'status', 'on_the_way'),
    coalesce((p->>'pad_users')::int, 0))
  on conflict (household_id) do update set
    evacuation_point_id = excluded.evacuation_point_id, total = excluded.total,
    babies = excluded.babies, children = excluded.children, adults = excluded.adults,
    elderly = excluded.elderly, reduced_mobility = excluded.reduced_mobility, pets = excluded.pets,
    daily_medicine = excluded.daily_medicine, power_machine = excluded.power_machine,
    needs = excluded.needs, other_need = excluded.other_need, status = excluded.status,
    pad_users = excluded.pad_users;
  return public.headcount_json(me);
end $$;

-- ---------- supply kinds ----------

alter table public.inventory_items drop constraint if exists inventory_items_supply_kind_check;

-- Old kinds: water_l is the same litres; the old pack kinds had other units,
-- so their stock is kept but untagged for staff to tag again (in pads, diapers).
update public.inventory_items set supply_kind = case supply_kind
    when 'water_l' then 'water' when 'first_aid_kit' then 'first_aid' else supply_kind end
  where supply_kind in ('water_l', 'first_aid_kit');
update public.inventory_items set supply_kind = null
  where supply_kind in ('baby_pack', 'sanitary_pack', 'soft_food');

alter table public.inventory_items add constraint inventory_items_supply_kind_check check (supply_kind in
  ('water', 'meal', 'rice', 'canned', 'noodles', 'oil', 'sugar', 'biscuits', 'porridge', 'milk_elderly',
   'infant_cereal', 'ors', 'blanket', 'mattress', 'mat', 'tent', 'toiletries', 'sanitary_pads', 'diapers',
   'formula', 'first_aid', 'paracetamol', 'clothes', 'wheelchair'));

-- ---------- supplies needed vs in stock ----------
-- The first six columns are as before, so callers keep working; "plan" is new.
-- security_invoker: staff see only their area. Expired stock is not counted.
drop view if exists public.shelter_supply_demand;
create view public.shelter_supply_demand with (security_invoker = on) as
with demand as (
  select e.resource_point_id,
         sum(h.total) as people, sum(h.babies) as babies, sum(h.elderly) as elderly,
         -- No age groups given, or a family registration (does not ask yet): half count.
         sum(case when h.babies + h.children + h.adults + h.elderly = 0 then h.total * 0.5
                  when h.family_group_id is not null then (h.adults + h.elderly) * 0.5
                  else h.pad_users end) as pad_users,
         count(*) filter (where 'paracetamol' = any (h.needs)) as paracetamol_families,
         sum(h.reduced_mobility) as mobility,
         sum(coalesce((select sum(v::int) from jsonb_each_text(h.common_sickness_summary) as j(k, v)), 0)
             + case when 'cold_medicine' = any (h.needs) then 1 else 0 end) as sick
  from public.headcounts h
  join public.evacuation_points e on e.id = h.evacuation_point_id
  where h.status in ('on_the_way', 'arrived') and h.expires_at > now() and e.resource_point_id is not null
  group by e.resource_point_id
), need as (
  select d.resource_point_id, k.kind, k.required, k.plan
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
       coalesce(s.qty, 0) as in_stock, greatest(n.required - coalesce(s.qty, 0), 0) as deficit, n.plan
from need n
join public.resource_points r on r.id = n.resource_point_id
left join stock s on s.resource_point_id = n.resource_point_id and s.supply_kind = n.kind;

grant select on public.shelter_supply_demand to authenticated;

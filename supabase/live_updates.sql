-- Staff changes reach open apps at once. Run last, after input_safety.sql.

-- A signal with no details: it only says "relief centres changed, load them again"
create table public.centre_changes (
  id bigint generated always as identity primary key,
  at timestamptz not null default now()
);
alter table public.centre_changes enable row level security;
create policy centre_changes_read on public.centre_changes for select to anon, authenticated using (true);
revoke insert, update, delete, truncate on public.centre_changes from anon, authenticated;
grant select on public.centre_changes to anon, authenticated;

create function private.centre_changed() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  -- A new row each time, because one shared row could make staff wait for each other
  insert into public.centre_changes default values;
  delete from public.centre_changes where id in (
    select id from public.centre_changes where at < now() - interval '1 day' limit 20 for update skip locked);
  return null;
end $$;
revoke execute on function private.centre_changed() from public;

create trigger evacuation_points_changed after insert or update or delete on public.evacuation_points
  for each statement execute function private.centre_changed();
-- Families on the way hold places, so they change what is free
create trigger headcounts_changed after insert or update or delete on public.headcounts
  for each statement execute function private.centre_changed();

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;
alter publication supabase_realtime add table public.centre_changes;

-- Staff may now set the capacity of a centre that came from places/centres.csv
alter table public.evacuation_points add column capacity_by_staff boolean not null default false;

create or replace function public.places_file_guard() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if old.code is null then return new; end if;
  if tg_table_name = 'evacuation_points' then
    if auth.uid() is not null then
      if (new.code, new.name, new.lat, new.lon, new.district, new.location_checked, new.resource_point_id)
         is distinct from (old.code, old.name, old.lat, old.lon, old.district, old.location_checked, old.resource_point_id) then
        raise exception 'This centre comes from places/centres.csv: change it there';
      end if;
      if new.capacity <> old.capacity then new.capacity_by_staff := true; end if;
    elsif old.capacity_by_staff and current_setting('role', true) = 'service_role' then
      -- The file loader must not undo a number staff typed in
      new.capacity := old.capacity;
      new.capacity_estimated := old.capacity_estimated;
    end if;
  elsif auth.uid() is not null
     and (new.code, new.name, new.lat, new.lon, new.district)
         is distinct from (old.code, old.name, old.lat, old.lon, old.district) then
    raise exception 'This resource point comes from places/resource_points.csv: change it there';
  end if;
  return new;
end $$;

-- Undo for confirm_headcount, only by the staff member who made the change
create function public.undo_confirm_headcount(p_household uuid, p_status text, p_people integer default 0)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  h public.headcounts;
  e public.evacuation_points;
  here integer;
  target integer := case when p_status = 'arrived' then p_people else 0 end;
begin
  if public.staff_role() is null then raise exception 'Staff only'; end if;
  if p_status is null or p_status not in ('on_the_way', 'arrived') then raise exception 'Choose on_the_way or arrived'; end if;
  if p_status = 'arrived' and (target is null or target not between 1 and 100) then
    raise exception 'People here must be between 1 and 100';
  end if;
  perform pg_advisory_xact_lock(hashtext('floodready:shelter_allocation'));
  select * into h from public.headcounts where household_id = p_household for update;
  if h.household_id is null or h.evacuation_point_id is null
     or not public.staff_covers_centre_id(h.evacuation_point_id) then
    raise exception 'This family is not going to a centre in your area';
  end if;
  if h.confirmed_by is distinct from (select auth.uid()) then
    raise exception 'Another staff member changed this family';
  end if;
  select * into e from public.evacuation_points where id = h.evacuation_point_id for update;
  here := case when h.status = 'arrived' then h.arrived_people else 0 end;
  if e.occupancy - here + target > e.capacity then
    raise exception 'Only % places left at %', e.capacity - e.occupancy + here, e.name;
  end if;
  -- A family put back on the way gets a new 6-hour hold
  update public.headcounts set status = p_status, arrived_people = target,
    confirmed_by = (select auth.uid()), confirmed_at = now()
  where household_id = p_household;
  update public.evacuation_points set occupancy = greatest(e.occupancy - here + target, 0) where id = e.id;
end $$;
revoke execute on function public.undo_confirm_headcount(uuid, text, integer) from public;
grant execute on function public.undo_confirm_headcount(uuid, text, integer) to authenticated;

-- Moves stock in one step, so a lost connection cannot lose or double it. Row rules still apply.
create function public.transfer_stock(p_item uuid, p_to uuid, p_quantity double precision) returns uuid
language plpgsql security invoker set search_path = ''
as $$
declare
  i public.inventory_items;
  landed uuid;
begin
  if p_quantity is null or not (p_quantity > 0 and p_quantity < 'infinity') then
    raise exception 'Amount must be more than 0';
  end if;
  update public.inventory_items set quantity = quantity - p_quantity
  where id = p_item and quantity >= p_quantity and resource_point_id <> p_to returning * into i;
  if i.id is null then raise exception 'Not enough stock left to move'; end if;
  update public.inventory_items set quantity = quantity + p_quantity
  where id = (select x.id from public.inventory_items x
              where x.resource_point_id = p_to and lower(x.name) = lower(i.name)
                and x.supply_kind is not distinct from i.supply_kind
                and x.expiry_date is not distinct from i.expiry_date limit 1)
  returning id into landed;
  if landed is null then
    insert into public.inventory_items (resource_point_id, name, quantity, catalogue_unit_id, expiry_date, supply_kind)
    values (p_to, i.name, p_quantity, i.catalogue_unit_id, i.expiry_date, i.supply_kind) returning id into landed;
  end if;
  return landed;
end $$;
revoke execute on function public.transfer_stock(uuid, uuid, double precision) from public;
grant execute on function public.transfer_stock(uuid, uuid, double precision) to authenticated;

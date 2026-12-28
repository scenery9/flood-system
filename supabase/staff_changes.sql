-- Record of what staff changed. Run last, after security_2.sql.
-- To read it, open the table in Supabase, or use the app's server as a Super Admin.

create table public.staff_changes (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  staff_id uuid,           -- empty when the change was made in the Supabase dashboard
  username text not null,
  what text not null,
  action text not null check (action in ('insert', 'update', 'delete')),
  row_id uuid not null,
  changes jsonb not null   -- {"column": [before, after]}
);
create index staff_changes_at_idx on public.staff_changes (at desc);
alter table public.staff_changes enable row level security;
create policy staff_changes_read on public.staff_changes for select to authenticated
  using ((select public.staff_role()) = 'super_admin');
revoke all on public.staff_changes from anon, authenticated, service_role;
grant select on public.staff_changes to authenticated;

create function private.record_staff_change() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  who text;
  b jsonb := case when tg_op = 'INSERT' then '{}' else to_jsonb(old) end;
  a jsonb := case when tg_op = 'DELETE' then '{}' else to_jsonb(new) end;
  diff jsonb;
begin
  select username into who from public.staff_profiles where id = (select auth.uid());
  if who is null then
    -- Families and the file loader are not staff. Staff accounts are always recorded.
    if tg_table_name <> 'staff_profiles' then return null; end if;
    who := 'dashboard';
  end if;
  select jsonb_object_agg(k, jsonb_build_array(b->k, a->k)) into diff
  from (select jsonb_object_keys(b || a) as k) keys
  where b->k is distinct from a->k
    and k not in ('phone', 'phone_enc')
    -- No family or health details, only what staff did
    and (tg_table_name <> 'headcounts' or k in ('status', 'arrived_people', 'evacuation_point_id'));
  if diff is null then return null; end if;
  insert into public.staff_changes (staff_id, username, what, action, row_id, changes)
  values (auth.uid(), who, tg_table_name, lower(tg_op),
          coalesce(a->>'id', b->>'id', a->>'household_id', b->>'household_id')::uuid, diff);
  return null;
end $$;

create function private.keep_staff_changes() returns trigger
language plpgsql set search_path = ''
as $$ begin raise exception 'Staff change records cannot be edited or deleted'; end $$;
revoke execute on function private.record_staff_change(), private.keep_staff_changes() from public;

create trigger staff_changes_keep before update or delete or truncate on public.staff_changes
  for each statement execute function private.keep_staff_changes();

do $$
declare t text;
begin
  foreach t in array array['evacuation_points', 'resource_points', 'inventory_items', 'headcounts', 'staff_profiles'] loop
    execute format('create trigger %1$s_record after insert or update or delete on public.%1$s
      for each row execute function private.record_staff_change()', t);
  end loop;
end $$;

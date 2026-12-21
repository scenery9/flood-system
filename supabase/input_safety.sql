-- Server-side text checks, so typed text is safe even if someone skips the app. Run last.
-- Blocks hidden control characters, text-direction tricks (they can fake how a name looks) and < >.
-- Based on the OWASP Input Validation Cheat Sheet (allow-list, check on the server too).

create or replace function public.is_safe_text(t text) returns boolean
language sql immutable set search_path = '' as $$
  select t is null or t !~ '[[:cntrl:]<>\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]';
$$;

-- "not valid" keeps old rows as they are, while every new or changed row is checked
alter table public.family_groups add constraint family_groups_name_safe check (public.is_safe_text(name)) not valid;
alter table public.family_members add constraint family_members_name_safe check (public.is_safe_text(display_name)) not valid;
alter table public.evacuation_points add constraint evacuation_points_name_safe
  check (public.is_safe_text(name) and length(name) <= 80) not valid;
alter table public.evacuation_points add constraint evacuation_points_hall_safe check (public.is_safe_text(hall_group)) not valid;
alter table public.inventory_items add constraint inventory_items_name_safe
  check (public.is_safe_text(name) and length(name) <= 80) not valid;
alter table public.resource_points add constraint resource_points_name_safe
  check (public.is_safe_text(name) and length(name) <= 80) not valid;
alter table public.staff_profiles add constraint staff_profiles_name_safe
  check (public.is_safe_text(full_name) and length(full_name) <= 80) not valid;

-- other_need is sealed (encrypted) by a later trigger, so check it first. Triggers run in name order.
create or replace function public.headcounts_check_other_need() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not public.is_safe_text(new.other_need) then
    raise exception 'Please use only letters, numbers and simple marks.' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists headcounts_check_other_need on public.headcounts;
create trigger headcounts_check_other_need before insert or update on public.headcounts
  for each row execute function public.headcounts_check_other_need();

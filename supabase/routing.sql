-- Rate limits for the route Edge Function (6/min and 60/day per phone). Run after schema.sql.

create table public.route_requests (
  user_id uuid not null,
  at timestamptz not null default now()
);
create index route_requests_user_idx on public.route_requests (user_id, at);
create index route_requests_at_idx on public.route_requests (at);
alter table public.route_requests enable row level security;

-- Returns false when the phone or everyone together is over a limit
create function public.route_allow() returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  now_ts timestamptz := now();
begin
  if me is null then raise exception 'Not signed in'; end if;
  perform pg_advisory_xact_lock(hashtext('route_allow'));
  delete from public.route_requests where at < now_ts - interval '1 day';
  if (select count(*) from public.route_requests where user_id = me and at > now_ts - interval '1 minute') >= 6
     or (select count(*) from public.route_requests where user_id = me) >= 60
     or (select count(*) from public.route_requests where at > now_ts - interval '1 minute') >= 35
     or (select count(*) from public.route_requests) >= 1800 then
    return false;
  end if;
  insert into public.route_requests (user_id, at) values (me, now_ts);
  return true;
end $$;
revoke execute on function public.route_allow() from public, anon;
grant execute on function public.route_allow() to authenticated;

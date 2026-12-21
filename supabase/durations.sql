-- How long a river has been at its JPS level, and how long it has been raining or dry. Run after reading_problems.sql.
-- A dip below the level shorter than 1 hour does not restart the clock.
-- Rain stops when hourly_mm (a rolling 60-minute total) reads 0, so gaps under 1 hour stay one spell
-- (1-hour dry gap: Molina-Sanchis et al. 2016, doi:10.1515/johh-2016-0024).
-- "at_least" is true when readings are missing for over an hour inside the spell, or the spell is older than the stored data.

create or replace function public.level_spell(code text, threshold double precision)
returns table (since timestamptz, at_least boolean)
language sql stable set search_path = ''
as $$
  with x as (
    select observed_at as t, level_m < threshold as below
    from public.jps_river_levels where station_code = code and observed_at > now() - interval '30 days'),
  g as (
    select t, below, count(*) filter (where changed) over (order by t) as grp
    from (select t, below, below is distinct from lag(below) over (order by t) as changed from x) c),
  runs as (
    select grp, bool_and(below) as below, min(t) as start_t from g group by grp),
  timed as (
    select below, start_t, lead(start_t) over (order by start_t) as next_start from runs),
  spell as (
    -- Start of the spell: just after the latest dip of 1 hour or more, else the oldest stored reading
    select coalesce(max(next_start) filter (where below and next_start - start_t >= interval '1 hour'),
                    (select min(t) from x)) as since,
           count(*) filter (where below and next_start - start_t >= interval '1 hour') = 0 as open_ended
    from timed)
  select s.since,
         s.open_ended or exists (
           select 1 from (select t - lag(t) over (order by t) as gap from x where t >= s.since) d
           where d.gap > interval '1 hour')
  from spell s where s.since is not null
$$;

create or replace function public.rain_spell(code text)
returns table (since timestamptz, at_least boolean, mm double precision)
language sql stable set search_path = ''
as $$
  with x as (
    select observed_at as t, coalesce(hourly_mm, 0) > 0 as wet, hourly_mm
    from public.jps_rainfall where station_code = code and observed_at > now() - interval '30 days'),
  spell as (
    select coalesce((select min(t) from x where t > (select max(t) from x where not wet)),
                    (select min(t) from x)) as since,
           not exists (select 1 from x where not wet) as open_ended)
  select s.since,
         s.open_ended or exists (
           select 1 from (select t - lag(t) over (order by t) as gap from x where t >= s.since) d
           where d.gap > interval '1 hour'),
         -- Each clock hour counts its last rolling 60-minute total
         (select sum(h.hourly_mm) from (
            select distinct on (date_trunc('hour', t)) hourly_mm from x
            where t >= s.since order by date_trunc('hour', t), t desc) h)
  from spell s where s.since is not null
$$;

create or replace view public.jps_latest with (security_invoker = on) as
select s.station_code, s.name, s.district, s.river_basin, s.lat, s.lon,
       s.wl_normal, s.wl_alert, s.wl_warning, s.wl_danger,
       r.level_m, r.observed_at as level_at,
       f.hourly_mm, f.observed_at as rain_at,
       s.state,
       s.wl_problem, s.wl_problem_at,
       ls.since as level_since, ls.at_least as level_since_at_least,
       rs.since as rain_since, rs.at_least as rain_since_at_least, rs.mm as rain_spell_mm,
       lr.last_rain_at
from public.jps_stations s
left join lateral (select level_m, observed_at from public.jps_river_levels l
                   where l.station_code = s.station_code
                   order by observed_at desc limit 1) r on true
left join lateral (select hourly_mm, observed_at from public.jps_rainfall x
                   where x.station_code = s.station_code
                   order by observed_at desc limit 1) f on true
-- Only at Alert or above, or while raining; "offset 0" checks that before the function runs, not after
left join lateral (select * from public.level_spell(s.station_code,
    case when r.level_m >= s.wl_danger then s.wl_danger
         when r.level_m >= s.wl_warning then s.wl_warning else s.wl_alert end)
  where s.wl_alert is not null and r.level_m >= s.wl_alert offset 0) ls on true
left join lateral (select * from public.rain_spell(s.station_code) where f.hourly_mm > 0 offset 0) rs on true
left join lateral (select max(observed_at) as last_rain_at from public.jps_rainfall x
                   where x.station_code = s.station_code and x.hourly_mm > 0
                     and x.observed_at > now() - interval '24 hours'
                     and coalesce(f.hourly_mm, 0) = 0
                   offset 0) lr on true;

grant execute on function public.level_spell(text, double precision), public.rain_spell(text)
  to anon, authenticated, service_role;

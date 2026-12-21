-- Why a station has no usable reading (offline, estimated, no_value, old_time, bad_time, glitch). Run after sources.sql.

alter table public.jps_stations
  add column if not exists wl_problem text
    check (wl_problem in ('offline', 'estimated', 'no_value', 'old_time', 'bad_time', 'glitch')),
  add column if not exists wl_problem_at timestamptz;

create or replace view public.jps_latest with (security_invoker = on) as
select s.station_code, s.name, s.district, s.river_basin, s.lat, s.lon,
       s.wl_normal, s.wl_alert, s.wl_warning, s.wl_danger,
       r.level_m, r.observed_at as level_at,
       f.hourly_mm, f.observed_at as rain_at,
       s.state,
       s.wl_problem, s.wl_problem_at
from public.jps_stations s
left join lateral (select level_m, observed_at from public.jps_river_levels l
                   where l.station_code = s.station_code
                   order by observed_at desc limit 1) r on true
left join lateral (select hourly_mm, observed_at from public.jps_rainfall x
                   where x.station_code = s.station_code
                   order by observed_at desc limit 1) f on true;

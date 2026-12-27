-- Ongoing or settled per flood spot. Run after flood_events.sql.
-- Settled when JKR marks it Completed, removes the notice, or 8 days after nearby rivers fall to Alert
-- (8 days from Campo et al. 2026, doi:10.1029/2025RG000885 and Munasinghe et al. 2023, doi:10.1038/s43247-023-01129-1)

-- One row per logger run that read the whole JKR list
create table if not exists public.jkr_run (
  ran_at    timestamptz primary key,
  incidents integer not null check (incidents >= 0)
);
alter table public.jkr_run enable row level security;
drop policy if exists jkr_run_read on public.jkr_run;
create policy jkr_run_read on public.jkr_run for select to anon, authenticated using (true);
grant select on public.jkr_run to anon, authenticated;
revoke insert, update, delete, truncate on public.jkr_run from anon, authenticated;
grant select, insert, delete on public.jkr_run to service_role;

create or replace view public.jkr_flood_event
with (security_invoker = true) as
with spot as (
  -- The app covers Selangor and Melaka, other states are logged for model training only
  select * from public.jkr_flood_spot where upper(trim(state)) in ('SELANGOR', 'MELAKA', 'MALACCA')
),
inc as (
  select s.spot_id, i.* from spot s join public.jkr_incident i on i.incident_id = any (s.incident_ids)
),
jkr as (
  select spot_id,
         bool_and(status = 'Completed')                                   as completed,
         max(updated_at)                                                  as updated_at,
         max(last_seen_at)                                                as last_listed_at,
         (array_agg(situation order by last_seen_at desc, incident_id))[1]   as situation,
         (array_agg(road_status order by last_seen_at desc, incident_id))[1] as road_status
  from inc group by spot_id
),
river as (
  select i.spot_id, g.station_code,
         max(g.station_name) as station_name, min(g.distance_km) as distance_km,
         coalesce(max(st.wl_alert), max(g.alert_m))     as alert_m,
         coalesce(max(st.wl_warning), max(g.warning_m)) as warning_m,
         coalesce(max(st.wl_danger), max(g.danger_m))   as danger_m
  from inc i
  join public.jkr_incident_gauges g on g.incident_id = i.incident_id and g.kind = 'river'
  left join public.jps_stations st on st.station_code = g.station_code
  group by i.spot_id, g.station_code
),
high as (
  select s.spot_id, s.occurred_at as t from spot s where s.occurred_at is not null
  union
  select r.spot_id, l.observed_at
  from river r join spot s using (spot_id)
  join public.jps_river_levels l on l.station_code = r.station_code
  where r.warning_m is not null and l.level_m >= r.warning_m
    and l.observed_at >= s.occurred_at - interval '1 day'
  union
  select i.spot_id, coalesce(g.observed_at, g.seen_at)
  from inc i join public.jkr_incident_gauges g on g.incident_id = i.incident_id and g.kind = 'river'
  join river r on r.spot_id = i.spot_id and r.station_code = g.station_code
  where r.warning_m is not null and g.level_m >= r.warning_m
),
gap as (
  select spot_id, t, lead(t) over (partition by spot_id order by t) as next_t from high
),
-- The clock starts at the first high moment followed by 8 quiet days
clock as (
  select spot_id, min(t) as rivers_fell_at
  from gap where next_t is null or next_t - t >= interval '8 days'
  group by spot_id
),
last_run as (
  select max(ran_at) as ran_at from public.jkr_run
),
settle as (
  select j.*, c.rivers_fell_at,
         case when j.completed then j.updated_at end                                  as completed_at,
         case when j.last_listed_at < (select ran_at from last_run) then j.last_listed_at end as removed_at,
         case when c.rivers_fell_at + interval '8 days' <= now()
              then c.rivers_fell_at + interval '8 days' end                           as rivers_quiet_at
  from spot s join jkr j using (spot_id) left join clock c using (spot_id)
),
status as (
  select spot_id, situation, road_status, last_listed_at, rivers_fell_at,
         least(completed_at, removed_at, rivers_quiet_at) as settled_at,
         case least(completed_at, removed_at, rivers_quiet_at)
           when completed_at then 'jkr_completed'
           when removed_at then 'jkr_removed'
           when rivers_quiet_at then 'rivers_normal_8_days'
         end as settled_reason
  from settle
),
rivers as (
  select r.spot_id,
         jsonb_agg(jsonb_build_object(
           'station_code', r.station_code, 'station_name', r.station_name,
           'distance_km', r.distance_km, 'alert_m', r.alert_m, 'warning_m', r.warning_m, 'danger_m', r.danger_m,
           'peak_m', greatest(
             (select max(l.level_m) from public.jps_river_levels l
              where l.station_code = r.station_code
                and l.observed_at between s.occurred_at - interval '1 day' and coalesce(st.settled_at, now())),
             (select max(g.level_m) from inc i join public.jkr_incident_gauges g
                on g.incident_id = i.incident_id and g.kind = 'river' and g.station_code = r.station_code
              where i.spot_id = r.spot_id)),
           'latest_m', (select l.level_m from public.jps_river_levels l
                        where l.station_code = r.station_code order by l.observed_at desc limit 1),
           'latest_at', (select max(l.observed_at) from public.jps_river_levels l
                         where l.station_code = r.station_code)
         ) order by r.distance_km) as rivers
  from river r join spot s using (spot_id) join status st using (spot_id)
  group by r.spot_id
)
select s.spot_id, s.incident_ids, s.reports, s.occurred_at, s.lat, s.lon, s.state, s.district,
       s.route_name, s.location_name, s.max_depth_m, s.is_verified,
       st.situation, st.road_status, st.last_listed_at, st.rivers_fell_at,
       case when st.settled_at is null then 'ongoing' else 'settled' end as status,
       st.settled_at, st.settled_reason,
       coalesce(rv.rivers, '[]'::jsonb) as rivers
from spot s
join status st using (spot_id)
left join rivers rv using (spot_id);

grant select on public.jkr_flood_event to anon, authenticated, service_role;

-- One-off fix for 4 Melaka stations stored twice on 19 Nov 2026. Moves readings to the original, then deletes the duplicate.

begin;

insert into public.jps_river_levels (station_code, observed_at, level_m)
select m.original, l.observed_at, l.level_m
  from public.jps_river_levels l
  join (values ('0270231WL', '0270231'), ('0290161WL', '2322415'),
               ('0290221WL', '029022WL'), ('0290301RF', '2421004')) as m(duplicate, original)
    on m.duplicate = l.station_code
 where exists (select 1 from public.jps_stations s where s.station_code = m.original)
on conflict (station_code, observed_at) do nothing;

insert into public.jps_rainfall (station_code, observed_at, hourly_mm, today_mm)
select m.original, r.observed_at, r.hourly_mm, r.today_mm
  from public.jps_rainfall r
  join (values ('0270231WL', '0270231'), ('0290161WL', '2322415'),
               ('0290221WL', '029022WL'), ('0290301RF', '2421004')) as m(duplicate, original)
    on m.duplicate = r.station_code
 where exists (select 1 from public.jps_stations s where s.station_code = m.original)
on conflict (station_code, observed_at) do nothing;

-- Only where the original exists, so nothing is lost
delete from public.jps_river_levels l
 using (values ('0270231WL', '0270231'), ('0290161WL', '2322415'),
               ('0290221WL', '029022WL'), ('0290301RF', '2421004')) as m(duplicate, original)
 where l.station_code = m.duplicate
   and exists (select 1 from public.jps_stations s where s.station_code = m.original);

delete from public.jps_rainfall r
 using (values ('0270231WL', '0270231'), ('0290161WL', '2322415'),
               ('0290221WL', '029022WL'), ('0290301RF', '2421004')) as m(duplicate, original)
 where r.station_code = m.duplicate
   and exists (select 1 from public.jps_stations s where s.station_code = m.original);

delete from public.jps_stations d
 using (values ('0270231WL', '0270231'), ('0290161WL', '2322415'),
               ('0290221WL', '029022WL'), ('0290301RF', '2421004')) as m(duplicate, original)
 where d.station_code = m.duplicate
   and exists (select 1 from public.jps_stations s where s.station_code = m.original);

commit;

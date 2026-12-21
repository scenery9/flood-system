-- A saved copy of jps_latest, refreshed every 5 minutes, so the app's station list always answers fast.
-- The live view can pass the 3-second limit for public requests when the database is cold.
-- Run after durations.sql and logger_schedule.sql. Safe to run again, for example after jps_latest gains columns.
-- Alerts and other server functions keep using the live jps_latest.

drop materialized view if exists public.jps_latest_snapshot;
create materialized view public.jps_latest_snapshot as select * from public.jps_latest;

-- Needed so the refresh does not block readers
create unique index jps_latest_snapshot_code on public.jps_latest_snapshot (station_code);

grant select on public.jps_latest_snapshot to anon, authenticated, service_role;

-- pg_cron runs as postgres, so the 3-second public limit does not apply
select cron.schedule(
  'refresh-jps-latest-snapshot',
  '*/5 * * * *',
  $$ refresh materialized view concurrently public.jps_latest_snapshot $$
);

-- To stop it, run select cron.unschedule('refresh-jps-latest-snapshot');

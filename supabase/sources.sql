-- National station ids, so readings still match when the Selangor feed is down. Run after places.sql.

alter table public.jps_stations
  add column if not exists jps_wl_id text,
  add column if not exists jps_rf_id text;

create index if not exists jps_stations_wl_id on public.jps_stations (jps_wl_id) where jps_wl_id is not null;
create index if not exists jps_stations_rf_id on public.jps_stations (jps_rf_id) where jps_rf_id is not null;

-- JPS readings from the logger. Run after schema.sql. Only the logger (service_role) can write.

create table public.jps_stations (
  station_code    text primary key,
  name            text not null,
  district        text,
  river_basin     text,
  lat             double precision check (lat between -90 and 90),
  lon             double precision check (lon between -180 and 180),
  has_river_level boolean not null default false,
  has_rainfall    boolean not null default false,
  wl_normal       double precision,
  wl_alert        double precision,
  wl_warning      double precision,
  wl_danger       double precision,
  updated_at      timestamptz not null default now()
);

-- Re-reading the same JPS observation is ignored
create table public.jps_river_levels (
  station_code text not null,
  observed_at  timestamptz not null,
  level_m      double precision not null check (level_m > -100 and level_m < 1000),
  primary key (station_code, observed_at)
);

-- hourly_mm is a rolling 60-minute total, so rain per interval comes from today_mm
create table public.jps_rainfall (
  station_code text not null,
  observed_at  timestamptz not null,
  hourly_mm    double precision check (hourly_mm >= 0 and hourly_mm < 1000),
  today_mm     double precision check (today_mm >= 0 and today_mm < 2000),
  primary key (station_code, observed_at)
);

alter table public.jps_stations enable row level security;
alter table public.jps_river_levels enable row level security;
alter table public.jps_rainfall enable row level security;

create policy jps_stations_read on public.jps_stations for select to anon, authenticated using (true);
create policy jps_levels_read on public.jps_river_levels for select to anon, authenticated using (true);
create policy jps_rain_read on public.jps_rainfall for select to anon, authenticated using (true);

grant select on public.jps_stations, public.jps_river_levels, public.jps_rainfall to anon, authenticated;
revoke insert, update, delete, truncate on public.jps_stations, public.jps_river_levels, public.jps_rainfall
  from anon, authenticated;
grant select, insert, update on public.jps_stations to service_role;
grant select, insert, delete on public.jps_river_levels, public.jps_rainfall to service_role;

create function public.jps_storage_mb() returns double precision
  language sql stable security definer set search_path = pg_catalog as
  $$ select pg_database_size(current_database()) / 1048576.0 $$;
revoke execute on function public.jps_storage_mb() from public, anon, authenticated;
grant execute on function public.jps_storage_mb() to service_role;

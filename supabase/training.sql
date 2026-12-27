-- Training-state readings for the model only. Run after readings.sql. Only the logger can read or write.

create table public.training_stations (
  station_code    text primary key,
  state           text not null,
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

create table public.training_river_levels (
  station_code text not null,
  observed_at  timestamptz not null,
  level_m      double precision not null check (level_m > -100 and level_m < 1000),
  primary key (station_code, observed_at)
);

create table public.training_rainfall (
  station_code text not null,
  observed_at  timestamptz not null,
  hourly_mm    double precision check (hourly_mm >= 0 and hourly_mm < 1000),
  today_mm     double precision check (today_mm >= 0 and today_mm < 2000),
  primary key (station_code, observed_at)
);

alter table public.training_stations enable row level security;
alter table public.training_river_levels enable row level security;
alter table public.training_rainfall enable row level security;

revoke all on public.training_stations, public.training_river_levels, public.training_rainfall from anon, authenticated;
grant select, insert, update on public.training_stations to service_role;
grant select, insert, delete on public.training_river_levels, public.training_rainfall to service_role;
-- Already ran this file before positions were added? Run only these two lines.
alter table public.training_stations add column if not exists lat double precision check (lat between -90 and 90);
alter table public.training_stations add column if not exists lon double precision check (lon between -180 and 180);

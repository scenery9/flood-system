-- 3-day rain forecast per river station (Open-Meteo and MET Malaysia). Run after readings.sql.

create table public.weather_forecast (
  station_code text not null,
  issued_at    timestamptz not null,
  valid_at     timestamptz not null,           -- rain in the hour ending at this time
  precip_mm    double precision check (precip_mm >= 0 and precip_mm < 1000),
  prob_pct     double precision check (prob_pct between 0 and 100),  -- share of models with >= 0.1 mm
  n_models     smallint,
  om_prob_pct  double precision check (om_prob_pct between 0 and 100),
  primary key (station_code, issued_at, valid_at)
);

create table public.met_forecast (
  station_code text not null,
  issued_at    timestamptz not null,
  valid_date   date not null,
  location_id  text,
  morning      text,
  afternoon    text,
  night        text,
  summary      text,
  rain_class   smallint check (rain_class between 0 and 4),
  thunder      smallint check (thunder in (0, 1)),
  primary key (station_code, issued_at, valid_date)
);

create table public.met_warning (
  station_code text not null,
  issued_at    timestamptz not null,
  valid_from   timestamptz,
  valid_to     timestamptz,
  kind         text not null check (kind in ('continuous_rain', 'heavy_rain', 'thunderstorm')),
  level        smallint not null check (level between 1 and 3),  -- 1 Waspada, 2 Buruk, 3 Bahaya
  title        text,
  primary key (station_code, issued_at, kind)
);

-- Latest outlook per station. day1 is the next 24 h, day2 is 24-48 h, day3 is 48-72 h.
create table public.weather_outlook (
  station_code      text primary key,
  updated_at        timestamptz not null,
  om_issued_at      timestamptz,
  met_issued_at     timestamptz,
  next_3h_mm        double precision,
  next_3h_prob      double precision,
  day1_mm double precision, day1_prob double precision, day1_om_prob double precision, day1_band smallint,
  day1_met_class smallint, day1_met_text text, day1_met_thunder smallint, day1_agree smallint,
  day2_mm double precision, day2_prob double precision, day2_om_prob double precision, day2_band smallint,
  day2_met_class smallint, day2_met_text text, day2_met_thunder smallint, day2_agree smallint,
  day3_mm double precision, day3_prob double precision, day3_om_prob double precision, day3_band smallint,
  day3_met_class smallint, day3_met_text text, day3_met_thunder smallint, day3_agree smallint,
  rain_days_3d      smallint,
  total_3d_mm       double precision,
  warning_level     smallint not null default 0,
  warning_kind      text,
  warning_title     text,
  warning_valid_to  timestamptz
);

create index weather_forecast_issued on public.weather_forecast (issued_at);
create index met_forecast_issued on public.met_forecast (issued_at);
create index met_warning_issued on public.met_warning (issued_at);

alter table public.weather_forecast enable row level security;
alter table public.met_forecast enable row level security;
alter table public.met_warning enable row level security;
alter table public.weather_outlook enable row level security;

create policy weather_forecast_read on public.weather_forecast for select to anon, authenticated using (true);
create policy met_forecast_read on public.met_forecast for select to anon, authenticated using (true);
create policy met_warning_read on public.met_warning for select to anon, authenticated using (true);
create policy weather_outlook_read on public.weather_outlook for select to anon, authenticated using (true);

grant select on public.weather_forecast, public.met_forecast, public.met_warning, public.weather_outlook
  to anon, authenticated;
revoke insert, update, delete, truncate
  on public.weather_forecast, public.met_forecast, public.met_warning, public.weather_outlook
  from anon, authenticated;
grant select, insert, update, delete
  on public.weather_forecast, public.met_forecast, public.met_warning, public.weather_outlook
  to service_role;

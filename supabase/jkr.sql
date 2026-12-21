-- JKR road incidents with nearby JPS readings. Run after readings.sql. No officer details are stored.

create table public.jkr_incident (
  incident_id      bigint primary key,
  type             text,
  type_ms          text,
  occurred_at      timestamptz,
  lat              double precision check (lat between -90 and 90),
  lon              double precision check (lon between -180 and 180),
  state            text,
  district         text,
  location_name    text,
  route_name       text,
  route_type       text,
  depth_m          double precision,       -- JKR also uses this for size when it is not a flood
  length_m         double precision,
  status           text,
  situation        text,
  road_status      text,
  road_status_code text,
  is_verified      smallint check (is_verified in (0, 1)),
  remarks          text,
  updated_at       timestamptz,
  url              text,
  last_seen_at     timestamptz not null
);

create table public.jkr_incident_seen (
  incident_id bigint not null references public.jkr_incident (incident_id) on delete cascade,
  seen_at     timestamptz not null,
  situation   text,
  road_status text,
  depth_m     double precision,
  primary key (incident_id, seen_at)
);

-- Up to 3 nearest river stations and rain gauges within 15 km
create table public.jkr_incident_gauges (
  incident_id  bigint not null references public.jkr_incident (incident_id) on delete cascade,
  seen_at      timestamptz not null,
  kind         text not null check (kind in ('river', 'rain')),
  rank         smallint not null check (rank between 1 and 10),
  station_code text not null,
  station_name text,
  distance_km  double precision,
  observed_at  timestamptz,
  level_m      double precision,
  alert_m      double precision,
  warning_m    double precision,
  danger_m     double precision,
  hourly_mm    double precision,
  today_mm     double precision,
  primary key (incident_id, seen_at, kind, rank)
);

create index jkr_incident_last_seen on public.jkr_incident (last_seen_at);
create index jkr_incident_seen_at on public.jkr_incident_seen (seen_at);
create index jkr_incident_gauges_seen_at on public.jkr_incident_gauges (seen_at);

alter table public.jkr_incident enable row level security;
alter table public.jkr_incident_seen enable row level security;
alter table public.jkr_incident_gauges enable row level security;

create policy jkr_incident_read on public.jkr_incident for select to anon, authenticated using (true);
create policy jkr_incident_seen_read on public.jkr_incident_seen for select to anon, authenticated using (true);
create policy jkr_incident_gauges_read on public.jkr_incident_gauges for select to anon, authenticated using (true);

grant select on public.jkr_incident, public.jkr_incident_seen, public.jkr_incident_gauges
  to anon, authenticated;
revoke insert, update, delete, truncate
  on public.jkr_incident, public.jkr_incident_seen, public.jkr_incident_gauges
  from anon, authenticated;
grant select, insert, update, delete
  on public.jkr_incident, public.jkr_incident_seen, public.jkr_incident_gauges
  to service_role;

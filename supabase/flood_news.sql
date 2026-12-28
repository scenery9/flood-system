-- News headlines about floods near a river station, for the Ongoing floods page. Run after jkr.sql.
-- Selangor and Melaka only. Safe to run again.

create table if not exists public.news_reports (
  url          text primary key check (url ~ '^https://[^\s"<>]+$' and length(url) <= 500),
  title        text not null check (length(title) between 5 and 200),
  site         text not null check (length(site) <= 60),
  published_at timestamptz not null,
  place        text not null check (length(place) <= 80),
  state        text not null check (state in ('Selangor', 'Melaka')),
  station_code text not null,
  station_name text not null check (length(station_name) <= 120),
  distance_km  real not null check (distance_km between 0 and 5)
);
create index if not exists news_reports_published on public.news_reports (published_at);

-- One row for each finished run, so the app can say when the news was last checked
create table if not exists public.news_run (
  id     smallint primary key default 1 check (id = 1),
  ran_at timestamptz not null
);

alter table public.news_reports enable row level security;
alter table public.news_run enable row level security;
drop policy if exists news_reports_read on public.news_reports;
create policy news_reports_read on public.news_reports for select to anon, authenticated using (true);
drop policy if exists news_run_read on public.news_run;
create policy news_run_read on public.news_run for select to anon, authenticated using (true);
revoke all on public.news_reports, public.news_run from anon, authenticated;
grant select on public.news_reports, public.news_run to anon, authenticated;
grant select, insert, update, delete on public.news_reports, public.news_run to service_role;

-- JKR reports from other states are kept for model training, so app users cannot read them
drop policy if exists jkr_incident_read on public.jkr_incident;
create policy jkr_incident_read on public.jkr_incident for select to anon, authenticated
  using (upper(trim(state)) in ('SELANGOR', 'MELAKA', 'MALACCA'));
drop policy if exists jkr_incident_seen_read on public.jkr_incident_seen;
create policy jkr_incident_seen_read on public.jkr_incident_seen for select to anon, authenticated
  using (exists (select 1 from public.jkr_incident i where i.incident_id = jkr_incident_seen.incident_id));
drop policy if exists jkr_incident_gauges_read on public.jkr_incident_gauges;
create policy jkr_incident_gauges_read on public.jkr_incident_gauges for select to anon, authenticated
  using (exists (select 1 from public.jkr_incident i where i.incident_id = jkr_incident_gauges.incident_id));

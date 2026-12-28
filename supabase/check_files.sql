-- Lists the setup files that this database is still missing, in the order to run them. Changes nothing.
select n as no, file as file_to_run
from (values
  (1, 'schema.sql', 'headcounts'), (2, 'readings.sql', 'jps_rainfall'),
  (3, 'staff_districts.sql', 'staff_covers_centre_id()'), (4, 'alerts.sql', 'alerts_drop_tokens()'),
  (5, 'routing.sql', 'route_allow()'), (6, 'public_reports.sql', 'reported_people()'),
  (7, 'household_groups.sql', 'headcounts.power_machine'), (8, 'places.sql', 'districts.state'),
  (9, 'sources.sql', 'jps_stations.jps_wl_id'), (10, 'reading_problems.sql', 'jps_stations.wl_problem'),
  (11, 'security.sql', 'staff_phone()'), (12, 'family.sql', 'set_family_headcount_status()'),
  (13, 'shelter.sql', 'allocate_family_shelter()'), (14, 'report_triage.sql', 'report_clusters()'),
  (15, 'weather.sql', 'weather_outlook'), (16, 'jkr.sql', 'jkr_incident_gauges'),
  (17, 'flood_events.sql', 'jkr_flood_spot'), (18, 'flood_status.sql', 'jkr_flood_event'),
  (19, 'relief_supplies.sql', 'headcounts.pad_users'), (20, 'arrivals.sql', 'headcounts.arrived_people'),
  (21, 'durations.sql', 'rain_spell()'), (22, 'training.sql', 'training_rainfall'),
  (23, 'input_safety.sql', 'is_safe_text()'), (24, 'live_updates.sql', 'transfer_stock()'),
  (25, 'security_2.sql', 'delete_my_data()'), (26, 'staff_changes.sql', 'staff_changes'),
  (27, 'flood_news.sql', 'news_reports')
) as t(n, file, adds)
where not case
  when adds like '%.%' then exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name || '.' || column_name = adds)
  when adds like '%()' then exists (select 1 from pg_proc
    where pronamespace = 'public'::regnamespace and proname || '()' = adds)
  else to_regclass('public.' || adds) is not null end
order by n;

-- Shows what fills the database, then gives back the empty space. The free limit is 500 MB.
-- Run ONE part at a time: select its lines in the SQL Editor, then press Run.

-- Part 1. Size of the whole database and of the 20 largest tables. Changes nothing.
select 'whole database' as name, pg_size_pretty(pg_database_size(current_database())) as size, null::bigint as rows_about
union all
(select n.nspname || '.' || c.relname, pg_size_pretty(pg_total_relation_size(c.oid)), c.reltuples::bigint
 from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where c.relkind in ('r', 'm') and n.nspname not in ('pg_catalog', 'information_schema')
 order by pg_total_relation_size(c.oid) desc limit 20);

-- Part 2. Rebuild the tables without their empty space. No rows are lost.
-- Run it after the nightly job has removed the old rain forecasts. Run each line by itself.
-- A table cannot be read or written while its line runs, so avoid times when a flood is near.
vacuum full analyze public.weather_forecast;
vacuum full analyze public.met_forecast;
vacuum full analyze public.jps_rainfall;
vacuum full analyze public.jps_river_levels;

-- Part 3. Do NOT run this yet. It deletes the Supabase copy of the four training states.
-- First check for two nights that the GitHub files match, then set TRAINING_IN_SUPABASE = False in
-- logger/jps_logger/archive.py and push. After that, remove the two dashes on the next line and run it.
-- drop table public.training_river_levels, public.training_rainfall, public.training_stations;

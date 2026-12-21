-- Deletes pg_cron run logs older than 7 days, every Sunday. Run after logger_schedule.sql.

select cron.schedule(
  'cleanup-cron-log',
  '0 19 * * 6',
  $$ delete from cron.job_run_details where end_time < now() - interval '7 days' $$
);

-- To stop it, run select cron.unschedule('cleanup-cron-log');

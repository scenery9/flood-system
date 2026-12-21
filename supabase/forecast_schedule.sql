-- Starts the AI forecast every hour at :30 from pg_cron, because GitHub's own schedule runs it only every 4 to 7 hours.
-- Reuses the 'github_actions_token' saved by logger_schedule.sql. Run once in the Supabase SQL editor.
select cron.schedule(
  'run-ai-forecast',
  '30 * * * *',
  $$
  select net.http_post(
    url := 'https://api.github.com/repos/scenery9/fyp-flood-system/actions/workflows/forecast.yml/dispatches',
    headers := jsonb_build_object(
      'Accept', 'application/vnd.github+json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'github_actions_token'),
      'X-GitHub-Api-Version', '2022-11-28',
      'User-Agent', 'fyp-flood-system-cron'),
    body := '{"ref":"main"}'::jsonb,
    timeout_milliseconds := 30000
  );
  $$
);
-- To stop it, run select cron.unschedule('run-ai-forecast');

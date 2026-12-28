-- Starts the "Log flood news and relief centres" job on GitHub every 3 hours. Run after flood_news.sql and logger_schedule.sql.

select cron.schedule(
  'run-flood-news',
  '47 */3 * * *',
  $$
  select net.http_post(
    url := 'https://api.github.com/repos/scenery9/fyp-flood-system/actions/workflows/log_floods.yml/dispatches',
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

-- To stop it, run select cron.unschedule('run-flood-news');

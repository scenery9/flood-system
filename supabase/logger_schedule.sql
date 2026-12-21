-- Starts the JPS logger every 15 min from pg_cron. Needs a GitHub token with Actions read and write. Never commit the token.

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

select vault.create_secret('PASTE-YOUR-GITHUB-TOKEN-HERE', 'github_actions_token'); -- <<< the fine-grained token

select cron.schedule(
  'run-jps-logger',
  '7,22,37,52 * * * *',
  $$
  select net.http_post(
    url := 'https://api.github.com/repos/scenery9/fyp-flood-system/actions/workflows/log_jps.yml/dispatches',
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

-- To stop it, run select cron.unschedule('run-jps-logger');

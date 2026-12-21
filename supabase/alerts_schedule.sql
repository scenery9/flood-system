-- Runs send-alerts every 15 min with pg_cron. Run after alerts.sql. Replace the two <<< values and never commit them.

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

select vault.create_secret('https://YOUR-PROJECT-REF.supabase.co', 'project_url');   -- <<< your Project URL
select vault.create_secret('PASTE-YOUR-ALERTS_CRON_SECRET-HERE', 'alerts_cron_secret'); -- <<< same text as the function secret

-- About 5 minutes after each logger run
select cron.schedule(
  'send-flood-alerts',
  '12,27,42,57 * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/send-alerts',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'alerts_cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
  $$
);

-- To stop it, run select cron.unschedule('send-flood-alerts');

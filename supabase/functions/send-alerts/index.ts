// Deploy with npx supabase functions deploy send-alerts --no-verify-jwt (checks ALERTS_CRON_SECRET)
import { handleSendAlerts } from '../_shared/send_alerts.ts';

Deno.serve((req) => handleSendAlerts(req, { env: (k) => Deno.env.get(k), fetch, now: () => new Date() }));

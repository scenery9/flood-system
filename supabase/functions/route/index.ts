// Deploy with npx supabase functions deploy route --no-verify-jwt (needs secret ORS_API_KEY)
import { handleRoute } from '../_shared/route.ts';

Deno.serve((req) => handleRoute(req, { env: (k) => Deno.env.get(k), fetch }));

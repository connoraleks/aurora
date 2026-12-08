import "server-only";

import { createClient as createSupabaseClient, type SupabaseClient } from "@supabase/supabase-js";
import { publicEnv } from "@/lib/env";
import { createClient as createCookieClient } from "@/lib/supabase/server";

export interface AuthedRequest {
  supabase: SupabaseClient;
  userId: string;
  via: "bearer" | "cookie";
}

/**
 * Authenticate an API request from either client:
 *  - Native apps (phase 2) send `Authorization: Bearer <supabase access token>`.
 *  - The web app sends its session cookie.
 * Either way the returned client queries as that user, so RLS applies identically.
 */
export async function authenticateRequest(request: Request): Promise<AuthedRequest | null> {
  const header = request.headers.get("authorization");
  if (header?.toLowerCase().startsWith("bearer ")) {
    const token = header.slice(7).trim();
    const env = publicEnv();
    const supabase = createSupabaseClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
    const { data, error } = await supabase.auth.getClaims(token);
    if (error || !data?.claims?.sub) return null;
    return { supabase, userId: data.claims.sub, via: "bearer" };
  }

  const supabase = await createCookieClient();
  const { data, error } = await supabase.auth.getClaims();
  if (error || !data?.claims?.sub) return null;
  return { supabase, userId: data.claims.sub, via: "cookie" };
}

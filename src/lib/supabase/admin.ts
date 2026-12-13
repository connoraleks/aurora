import "server-only";

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { publicEnv } from "@/lib/env";

/**
 * Service-role client for server jobs that act for nobody in particular (sending
 * notifications). Bypasses RLS, so only use it where no user input decides what it reads.
 * Needs SUPABASE_SECRET_KEY (Supabase → Project Settings → API keys → secret key);
 * returns null when it isn't set.
 */
export function createAdminClient(): SupabaseClient | null {
  const key = (process.env.SUPABASE_SECRET_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY)?.trim();
  if (!key) return null;
  return createClient(publicEnv().NEXT_PUBLIC_SUPABASE_URL, key, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}

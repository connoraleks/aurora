import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { publicEnv } from "@/lib/env";

type ClaimsOptions = NonNullable<Parameters<SupabaseClient["auth"]["getClaims"]>[1]>;
export type Jwks = NonNullable<ClaimsOptions["jwks"]>;

/**
 * Supabase's public signing keys, for checking sign-in tokens without asking Supabase.
 *
 * supabase-js keeps these in memory only, and the website's functions are often freshly
 * started, so about half of the iPhone app's /api/v1 calls fetched them again first
 * (139 fetches on 2026-12-16 at ~160 ms p75) before any real work. This copy goes through
 * Vercel's data cache, shared by every instance, for an hour. A token signed with a key
 * that isn't in this copy (just rotated) still works: supabase-js then fetches the keys
 * itself. Undefined when they can't be read, which also leaves it to supabase-js.
 */
export async function signingKeys(): Promise<Jwks | undefined> {
  const env = publicEnv();
  try {
    const response = await fetch(`${env.NEXT_PUBLIC_SUPABASE_URL}/auth/v1/.well-known/jwks.json`, {
      headers: { apikey: env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY },
      next: { revalidate: 3600 },
      signal: AbortSignal.timeout(3000),
    });
    if (!response.ok) return undefined;
    const body = (await response.json()) as Partial<Jwks>;
    return Array.isArray(body.keys) && body.keys.length > 0 ? { keys: body.keys } : undefined;
  } catch {
    return undefined;
  }
}

/** Options for getClaims that use the cached keys when there are some. */
export async function claimsOptions(): Promise<ClaimsOptions> {
  const jwks = await signingKeys();
  return jwks ? { jwks } : {};
}

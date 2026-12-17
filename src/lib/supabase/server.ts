import "server-only";

import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { cache } from "react";
import { publicEnv } from "@/lib/env";
import { claimsOptions } from "@/lib/supabase/jwks";

/** Supabase client for Server Components, Server Functions and Route Handlers (cookie session). */
export async function createClient() {
  const env = publicEnv();
  const cookieStore = await cookies();
  return createServerClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, {
    cookies: {
      getAll: () => cookieStore.getAll(),
      setAll(cookiesToSet) {
        try {
          cookiesToSet.forEach(({ name, value, options }) => cookieStore.set(name, value, options));
        } catch {
          // Called from a Server Component, where cookies are read-only. The proxy
          // refreshes the session on every request, so this is safe to ignore.
        }
      },
    },
  });
}

export interface Viewer {
  id: string;
  email: string | null;
}

/**
 * The signed-in user, verified (JWT signature checked, not just decoded).
 * Cached per request so layouts and pages can both call it.
 */
export const getViewer = cache(async (): Promise<Viewer | null> => {
  const [supabase, options] = await Promise.all([createClient(), claimsOptions()]);
  const { data, error } = await supabase.auth.getClaims(undefined, options);
  if (error || !data?.claims?.sub) return null;
  return { id: data.claims.sub, email: (data.claims.email as string | undefined) ?? null };
});

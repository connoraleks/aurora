"use client";

import type { SupabaseClient } from "@supabase/supabase-js";

let pending: Promise<SupabaseClient> | undefined;

/**
 * The browser Supabase client, loaded on first use instead of with the page.
 *
 * supabase-js (sign-in, realtime, storage and all) is about 70 KB gzipped, roughly three
 * quarters of each app page's own code. Nothing needs it before the page is up: the
 * notification badges and the achievement check (in the app layout) call the database after
 * it draws, and sign-in with Apple/Google and photo uploads only on a tap. So it loads here,
 * on first use, and no page waits for it. Use this, not `@/lib/supabase/client`, in client
 * components.
 */
export function browserClient(): Promise<SupabaseClient> {
  pending ??= import("@/lib/supabase/client")
    .then((m) => m.createClient())
    .catch((error: unknown) => {
      pending = undefined;
      throw error;
    });
  return pending;
}

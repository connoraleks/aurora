import "server-only";

import { NextResponse } from "next/server";
import type { SupabaseClient } from "@supabase/supabase-js";

/**
 * Per-reader budgets for lookups that spend quotas every reader shares (Open Library,
 * Google Books, Metron). The database keeps the count: public.take_rate_limit().
 *   book_search: 60 a minute, 1000 a day (full searches; suggestions are free)
 *   comics:      20 a minute, 300 a day, and 25 a minute for everyone together
 */
export type RateBucket = "book_search" | "comics";

/** True when the signed-in reader may make one more call of this kind (and counts it). */
export async function withinRateLimit(supabase: SupabaseClient, bucket: RateBucket): Promise<boolean> {
  const { data, error } = await supabase.rpc("take_rate_limit", { p_bucket: bucket });
  if (error) {
    // Don't lock everyone out because the counter itself failed (or isn't deployed yet).
    console.error(`rate limit ${bucket}: ${error.message}`);
    return true;
  }
  return data === true;
}

export const RATE_LIMITED_MESSAGE = "That's a lot of lookups in a short time. Try again in a minute.";

export function rateLimited(): NextResponse {
  return NextResponse.json(
    { error: RATE_LIMITED_MESSAGE, code: "rate_limited" },
    { status: 429, headers: { "Retry-After": "60", "Cache-Control": "no-store" } },
  );
}

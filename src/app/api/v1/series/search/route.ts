import { NextResponse } from "next/server";
import { preferredLanguage } from "@/domain/covers";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { MIN_SERIES_QUERY, searchSeries } from "@/lib/series";
import { authenticateRequest } from "@/lib/supabase/request";

// Covers nobody picked yet are looked up after the answer is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

/**
 * GET /api/v1/series/search?q=red+ris — book series that fit the typed words, best first (up to
 * 8), each with its author, how many books it has and its first covers. Signed-in only (cookie or
 * bearer). Catalogs that aren't answering give a shorter list, not an error: Search still shows
 * the series of your own books.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const q = (new URL(request.url).searchParams.get("q") ?? "").trim();
  if (q.length < MIN_SERIES_QUERY) return NextResponse.json({ results: [] });
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();
  const results = await searchSeries(auth.supabase, q, preferredLanguage(request.headers.get("accept-language")));
  return NextResponse.json({ results }, { headers: { "Cache-Control": results.length ? "private, max-age=300" : "no-store" } });
}

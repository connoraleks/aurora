import { NextResponse } from "next/server";
import { MIN_AUTHOR_QUERY, searchAuthors } from "@/lib/authors";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/authors/search?q=le+guin — authors from Open Library that fit the typed words,
 * best first (up to 8). Signed-in only (cookie or bearer), so it can't be used as an open proxy.
 * A catalog that isn't answering gives an empty list: Search still shows the authors of your
 * own books.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const q = (new URL(request.url).searchParams.get("q") ?? "").trim();
  if (q.length < MIN_AUTHOR_QUERY) return NextResponse.json({ results: [] });
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();
  try {
    const results = await searchAuthors(q);
    return NextResponse.json({ results }, { headers: { "Cache-Control": results.length ? "private, max-age=300" : "no-store" } });
  } catch (error) {
    console.warn("Author search failed", error);
    return NextResponse.json({ results: [] }, { headers: { "Cache-Control": "no-store" } });
  }
}

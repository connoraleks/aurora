import { NextResponse } from "next/server";
import { z } from "zod";
import { preferredLanguage } from "@/domain/covers";
import { SearchUnavailableError } from "@/lib/book-search";
import { findFreeBooks } from "@/lib/club-library";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/free?club=ID&q=frankenstein: free books to put in a club's library (Standard
 * Ebooks and LibriVox editions). With no `q`, a few classics the club doesn't have yet.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const params = new URL(request.url).searchParams;
  const club = z.uuid().safeParse(params.get("club"));
  if (!club.success) return NextResponse.json({ error: "bad_request" }, { status: 400 });
  const q = params.get("q") ?? "";
  // A search reaches Open Library, whose quota every reader shares.
  if (q.trim().length >= 2 && !(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();
  try {
    const results = await findFreeBooks(auth.supabase, club.data, q, preferredLanguage(request.headers.get("accept-language")));
    return NextResponse.json({ results }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    if (error instanceof SearchUnavailableError) return NextResponse.json({ error: "search_unavailable" }, { status: 503 });
    throw error;
  }
}

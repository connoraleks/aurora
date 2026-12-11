import { NextResponse } from "next/server";
import { preferredLanguage } from "@/domain/covers";
import { searchBooks } from "@/lib/book-search";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/search?q=piranesi — book metadata from Open Library / Google Books.
 * Signed-in only (cookie or bearer), so the endpoint can't be used as an open proxy.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const q = new URL(request.url).searchParams.get("q") ?? "";
  if (q.trim().length < 2) return NextResponse.json({ results: [] });

  // Covers and ISBNs come from an edition in the reader's language (browser or iPhone setting).
  const results = await searchBooks(q, 12, preferredLanguage(request.headers.get("accept-language")));
  return NextResponse.json({ results }, { headers: { "Cache-Control": "private, max-age=300" } });
}

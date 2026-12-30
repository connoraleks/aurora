import { NextResponse } from "next/server";
import { preferredLanguage } from "@/domain/covers";
import { knownBooks, searchBooks, SearchUnavailableError, suggestBooks } from "@/lib/book-search";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { wearLibraryCovers } from "@/lib/suggested-covers";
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

  const lang = preferredLanguage(request.headers.get("accept-language"));
  const known = (candidates: Parameters<typeof knownBooks>[2]) => knownBooks(auth.supabase, auth.userId, candidates);
  const covers = (books: Parameters<typeof wearLibraryCovers>[1]) => wearLibraryCovers(auth.supabase, books, lang, { lookUp: false });

  // ?suggest=1 is the instant half of search-as-you-type: a saved answer or matches from our
  // own title index, never a wait on the catalogs. The app asks for both and shows this first.
  if (new URL(request.url).searchParams.get("suggest") === "1") {
    const { results, partial } = await suggestBooks(q, 12, lang, { known, covers });
    return NextResponse.json({ results, partial }, { headers: { "Cache-Control": "no-store" } });
  }

  // Covers and ISBNs come from an edition in the reader's language (browser or iPhone setting).
  // Books the reader, their friends or clubs already have are tagged and kept as the one
  // copy of their title, so everyone lands on the same book.
  // Full searches reach Open Library and Google Books, whose quotas every reader shares.
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();

  let results;
  try {
    results = await searchBooks(q, 12, lang, { known, covers, saved: true });
  } catch (error) {
    // The catalogs are down: say so, rather than "no matches".
    if (error instanceof SearchUnavailableError) return NextResponse.json({ error: "search_unavailable" }, { status: 503 });
    throw error;
  }
  // An empty answer is never kept: if a catalog hiccup caused it, the phone or browser would
  // go on showing "no matches" for that search until the copy expired.
  return NextResponse.json({ results }, { headers: { "Cache-Control": results.length ? "private, max-age=60" : "no-store" } });
}

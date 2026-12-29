import { NextResponse } from "next/server";
import { z } from "zod";
import { loadBookDetails, loadChapterCount } from "@/lib/book-details";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/:bookId/details — "About this book" for the iPhone app: description
 * (with the catalog it came from), up to three genres, its awards, first-published year, page count and
 * how many chapters it has ("41 chapters": credits and part headings left out).
 * The first request for a book looks the description and the audiobook up and saves them.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/details">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const [details, chaptersBefore] = await Promise.all([loadBookDetails(auth.supabase, bookId), loadChapterCount(auth.supabase, bookId)]);
  if (!details) return NextResponse.json({ error: "not found" }, { status: 404 });
  const { audioLookup, ...about } = details;
  const chapterCount = audioLookup === "found" ? await loadChapterCount(auth.supabase, bookId) : chaptersBefore;
  // An answer without the audiobook that is still being looked up isn't kept: the next visit asks again.
  const keep = audioLookup === "late" ? "private, no-store" : "private, max-age=3600";
  return NextResponse.json({ ...about, chapterCount }, { headers: { "Cache-Control": keep } });
}

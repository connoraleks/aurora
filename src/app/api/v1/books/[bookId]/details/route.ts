import { NextResponse } from "next/server";
import { z } from "zod";
import { chapterCount, mergeChapters } from "@/domain/chapters";
import { loadBookDetails } from "@/lib/book-details";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/:bookId/details — "About this book" for the iPhone app: description
 * (with the catalog it came from), up to three genres, its awards, first-published year, page count and
 * how many chapters it has ("41 chapters": credits and part headings left out).
 * The first request for a book looks the description up and saves it.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/details">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const [details, { data: rows }] = await Promise.all([
    loadBookDetails(auth.supabase, bookId),
    auth.supabase.from("book_chapters").select("kind, title, start_percent, start_seconds").eq("book_id", bookId).order("idx"),
  ]);
  if (!details) return NextResponse.json({ error: "not found" }, { status: 404 });
  const all = (rows ?? []) as { kind: string; title: string; start_percent: number | string | null; start_seconds: number | null }[];
  const chapters = mergeChapters({
    text: all.filter((r) => r.kind === "text").map((r) => ({ title: r.title, startPercent: Number(r.start_percent) })),
    audio: all.filter((r) => r.kind === "audio").map((r) => ({ title: r.title, startSeconds: r.start_seconds ?? 0 })),
    audioSeconds: details.audioSeconds,
  });
  return NextResponse.json({ ...details, chapterCount: chapterCount(chapters.map((c) => c.title)) }, { headers: { "Cache-Control": "private, max-age=3600" } });
}

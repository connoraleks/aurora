import { NextResponse } from "next/server";
import { z } from "zod";
import { loadBookDetails } from "@/lib/book-details";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/:bookId/details — "About this book" for the iPhone app: description
 * (with the catalog it came from), up to three genres, first-published year and page count.
 * The first request for a book looks the description up and saves it.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/details">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const details = await loadBookDetails(auth.supabase, bookId);
  if (!details) return NextResponse.json({ error: "not found" }, { status: 404 });
  return NextResponse.json(details, { headers: { "Cache-Control": "private, max-age=3600" } });
}

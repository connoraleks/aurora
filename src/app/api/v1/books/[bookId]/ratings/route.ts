import { NextResponse } from "next/server";
import { z } from "zod";
import { loadBookRatings } from "@/lib/discovery";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/:bookId/ratings — "What readers say": Book Worms readers' rating and
 * moods (numbers only), Open Library's rating and want-to-read count, and Google Books'
 * rating with its link. Any source can be null.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/ratings">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const { data: book } = await auth.supabase
    .from("books")
    .select("id, title, authors, isbn13, open_library_id")
    .eq("id", bookId)
    .maybeSingle<{
      id: string;
      title: string;
      authors: string[];
      isbn13: string | null;
      open_library_id: string | null;
    }>();
  if (!book) return NextResponse.json({ error: "not found" }, { status: 404 });

  const ratings = await loadBookRatings(auth.supabase, book);
  return NextResponse.json(ratings, { headers: { "Cache-Control": "private, max-age=3600" } });
}

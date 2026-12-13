import { NextResponse } from "next/server";
import { z } from "zod";
import { preferredLanguage } from "@/domain/covers";
import { listCoverOptions, type CoverBook } from "@/lib/covers";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET  /api/v1/books/:bookId/covers — every edition's cover to choose from, best first,
 *      in the reader's language (Accept-Language).
 * POST /api/v1/books/:bookId/covers { "coverUrl": "https://covers.openlibrary.org/b/id/…-L.jpg" }
 *      — cover art for the reader's own copy (shown on their shelf, bookcase and activity);
 *      { "coverUrl": null } goes back to the book's cover. Must be on their shelf.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/covers">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const [{ data: book }, { data: mine }] = await Promise.all([
    auth.supabase.from("books").select("id, title, authors, isbn13, open_library_id, cover_url").eq("id", bookId).maybeSingle<CoverBook>(),
    auth.supabase.from("user_books").select("cover_url").eq("user_id", auth.userId).eq("book_id", bookId).maybeSingle<{ cover_url: string | null }>(),
  ]);
  if (!book) return NextResponse.json({ error: "not found" }, { status: 404 });

  // `current` marks what the reader sees now: their own pick, else the book's cover.
  const load = () =>
    listCoverOptions({ ...book, cover_url: mine?.cover_url ?? book.cover_url }, preferredLanguage(request.headers.get("accept-language")));
  try {
    // One more try before giving up: the lookups that worked are cached, so the second pass
    // only repeats the one that failed.
    const options = await load().catch(async (error) => {
      console.warn("Cover options failed, trying again", book.open_library_id, (error as Error).message);
      await new Promise((resolve) => setTimeout(resolve, 500));
      return load();
    });
    return NextResponse.json({ options, custom: !!mine?.cover_url, defaultCoverUrl: book.cover_url }, { headers: { "Cache-Control": "private, max-age=300" } });
  } catch (error) {
    console.warn("Cover options failed", book.open_library_id, (error as Error).message);
    return NextResponse.json({ error: "Open Library didn't answer. Try again in a minute." }, { status: 502 });
  }
}

export async function POST(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/covers">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  const body = z.object({ coverUrl: z.string().max(200).nullable() }).safeParse(await request.json().catch(() => null));
  if (!z.uuid().safeParse(bookId).success || !body.success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const { error } = await auth.supabase.rpc("set_my_book_cover", { p_book: bookId, p_cover_url: body.data.coverUrl });
  if (error) return NextResponse.json({ error: error.message }, { status: error.code === "42501" ? 403 : 400 });
  return NextResponse.json({ coverUrl: body.data.coverUrl });
}

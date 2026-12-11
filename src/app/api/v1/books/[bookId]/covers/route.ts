import { NextResponse } from "next/server";
import { z } from "zod";
import { preferredLanguage } from "@/domain/covers";
import { listCoverOptions, type CoverBook } from "@/lib/covers";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET  /api/v1/books/:bookId/covers — every edition's cover to choose from, best first,
 *      in the reader's language (Accept-Language).
 * POST /api/v1/books/:bookId/covers { "coverUrl": "https://covers.openlibrary.org/b/id/…-L.jpg" }
 *      — use that cover for the book. Readers of the book only (the RPC checks).
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/covers">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const { data: book } = await auth.supabase
    .from("books")
    .select("id, title, authors, isbn13, open_library_id, cover_url")
    .eq("id", bookId)
    .maybeSingle<CoverBook>();
  if (!book) return NextResponse.json({ error: "not found" }, { status: 404 });

  try {
    const options = await listCoverOptions(book, preferredLanguage(request.headers.get("accept-language")));
    return NextResponse.json({ options }, { headers: { "Cache-Control": "private, max-age=300" } });
  } catch {
    return NextResponse.json({ error: "Open Library didn't answer. Try again in a minute." }, { status: 502 });
  }
}

export async function POST(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/covers">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  const body = z.object({ coverUrl: z.string().max(200) }).safeParse(await request.json().catch(() => null));
  if (!z.uuid().safeParse(bookId).success || !body.success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const { error } = await auth.supabase.rpc("set_book_cover", { p_book: bookId, p_cover_url: body.data.coverUrl });
  if (error) return NextResponse.json({ error: error.message }, { status: error.code === "42501" ? 403 : 400 });
  return NextResponse.json({ coverUrl: body.data.coverUrl });
}

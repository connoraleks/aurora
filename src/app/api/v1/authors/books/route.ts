import { NextResponse } from "next/server";
import { isOpenLibraryAuthorKey } from "@/domain/author-search";
import { tagKnownBooks } from "@/domain/book-search";
import { findAuthor } from "@/lib/authors";
import { knownBooks } from "@/lib/book-search";
import { worksByAuthor } from "@/lib/discovery";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/authors/books?name=Ursula+K.+Le+Guin&key=OL31353A — the author page's catalog
 * half: what Open Library knows about the author, and their books, most read first (up to 40),
 * tagged like book search results (on your shelf, read by friends). `key` is optional.
 * Signed-in only. 503 search_unavailable when the catalog isn't answering.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const params = new URL(request.url).searchParams;
  const name = (params.get("name") ?? "").trim().slice(0, 200);
  if (name.length < 2) return NextResponse.json({ error: "name_required" }, { status: 400 });
  const key = isOpenLibraryAuthorKey(params.get("key")) ? params.get("key") : null;
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();

  try {
    const [author, works] = await Promise.all([findAuthor(name, key), worksByAuthor(name, key)]);
    const books = tagKnownBooks(works, await knownBooks(auth.supabase, auth.userId, works));
    return NextResponse.json({ author, books }, { headers: { "Cache-Control": books.length ? "private, max-age=300" : "no-store" } });
  } catch (error) {
    console.warn("Author books failed", error);
    return NextResponse.json({ error: "search_unavailable" }, { status: 503, headers: { "Cache-Control": "no-store" } });
  }
}

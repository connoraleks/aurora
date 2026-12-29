import { NextResponse } from "next/server";
import { preferredLanguage } from "@/domain/covers";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { booksInSeries } from "@/lib/series";
import { authenticateRequest } from "@/lib/supabase/request";

// Covers nobody picked yet are looked up after the answer is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

/**
 * GET /api/v1/series/books?name=Dune&author=Frank+Herbert — a series' page beyond your own
 * shelf: its books in reading order, in your language, each tagged like a book search result (on
 * your shelf, read by friends). `author` is optional: it tells two series of one name apart.
 * Signed-in only. 503 search_unavailable when no catalog is answering.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const params = new URL(request.url).searchParams;
  const name = (params.get("name") ?? "").trim().slice(0, 200);
  const author = (params.get("author") ?? "").trim().slice(0, 200) || null;
  if (!name) return NextResponse.json({ error: "name_required" }, { status: 400 });
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();
  try {
    const found = await booksInSeries(auth.supabase, auth.userId, name, author, preferredLanguage(request.headers.get("accept-language")));
    return NextResponse.json(found, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    console.warn("Series books failed", error);
    return NextResponse.json({ error: "search_unavailable" }, { status: 503, headers: { "Cache-Control": "no-store" } });
  }
}

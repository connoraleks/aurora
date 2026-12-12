import { toGoodreadsCsv, type ExportEntry } from "@/domain/goodreads-export";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/me/export/goodreads — the reader's library as a Goodreads-format CSV, ready for
 * Goodreads' "Import books" (StoryGraph and Hardcover take it too). Cookie or bearer token;
 * queries run under RLS as the reader.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return new Response("Sign in first.", { status: 401 });
  const { supabase, userId } = auth;

  // Paged: the Data API caps a response at 1000 rows.
  const rows: (Omit<ExportEntry, "shelves"> & { id: string })[] = [];
  for (let from = 0; from < 50_000; from += 1000) {
    const { data, error } = await supabase
      .from("user_books")
      .select(
        "id, status, format, rating, review, review_has_spoilers, finished_on, created_at, read_count, total_pages, book:books!inner(title, authors, isbn13, goodreads_id, page_count, published_year, series_name, series_position)",
      )
      .eq("user_id", userId)
      .order("created_at")
      .range(from, from + 999);
    if (error) return new Response("Couldn't read your library. Try again.", { status: 500 });
    rows.push(...((data ?? []) as unknown as typeof rows));
    if (!data || data.length < 1000) break;
  }

  const { data: collections } = await supabase
    .from("collections")
    .select("name, books:collection_books(user_book_id)")
    .eq("user_id", userId)
    .order("position");
  const shelvesOf = new Map<string, string[]>();
  for (const c of (collections ?? []) as { name: string; books: { user_book_id: string }[] }[]) {
    for (const b of c.books ?? []) shelvesOf.set(b.user_book_id, [...(shelvesOf.get(b.user_book_id) ?? []), c.name]);
  }

  const csv = toGoodreadsCsv(rows.map((r) => ({ ...r, shelves: shelvesOf.get(r.id) ?? [] })));
  const day = new Date().toISOString().slice(0, 10);
  return new Response(csv, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="book-worms-library-${day}.csv"`,
      "Cache-Control": "private, no-store",
    },
  });
}

import "server-only";

import { pickSeries, type HardcoverSeriesLink } from "@/domain/hardcover";
import { call } from "@/lib/hardcover";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Fill in the series of catalog books that don't have one yet, from Hardcover (the app's own
 * key, HARDCOVER_API_TOKEN), so a stack of "Dungeon Crawler Carl" books is named after the
 * series rather than the author. By ISBN first, else by exact title and first author. Each
 * book is asked about at most once a month (books.series_checked_at), found or not.
 * Only catalog fields are written (series name, number, count, slug, Hardcover id), with the
 * service role, because readers can't edit the shared catalog. Never throws.
 */

const RECHECK_MS = 30 * 86_400_000;
const TIMEOUT_MS = 2500;
const MAX_BOOKS = 20;

const SERIES = "book_series { position featured series { id name slug books_count primary_books_count } }";

const BY_ISBN = `query SeriesByIsbn($isbns: [String!]!) {
  editions(where: {isbn_13: {_in: $isbns}}, limit: 100) { isbn_13 book { ${SERIES} } }
}`;

const BY_TITLE = `query SeriesByTitle($title: String!) {
  books(where: {title: {_eq: $title}}, order_by: {users_count: desc}, limit: 5) {
    contributions { author { name } }
    ${SERIES}
  }
}`;

interface CatalogBook {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
}

const norm = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();

async function withTimeout<T>(p: Promise<T>): Promise<T> {
  return Promise.race([p, new Promise<never>((_, reject) => setTimeout(() => reject(new Error("timeout")), TIMEOUT_MS))]);
}

async function lookup(key: string, books: CatalogBook[]): Promise<Map<string, HardcoverSeriesLink | null>> {
  const out = new Map<string, HardcoverSeriesLink | null>();
  const isbns = [...new Set(books.map((b) => b.isbn13).filter((i): i is string => !!i))];
  if (isbns.length) {
    const data = await withTimeout(
      call<{ editions: { isbn_13: string | null; book: { book_series: HardcoverSeriesLink[] | null } | null }[] }>(
        key,
        BY_ISBN,
        { isbns },
      ),
    );
    for (const e of data.editions ?? []) {
      const series = pickSeries(e.book?.book_series);
      for (const b of books) if (b.isbn13 && b.isbn13 === e.isbn_13 && series && !out.get(b.id)) out.set(b.id, series);
    }
  }
  await Promise.all(
    books
      .filter((b) => !out.get(b.id))
      .map(async (b) => {
        const data = await withTimeout(
          call<{ books: { contributions: { author: { name: string } | null }[] | null; book_series: HardcoverSeriesLink[] | null }[] }>(
            key,
            BY_TITLE,
            { title: b.title },
          ),
        ).catch(() => ({ books: [] }));
        const author = b.authors[0] ? norm(b.authors[0]) : null;
        const hit = (data.books ?? []).find(
          (h) => !author || (h.contributions ?? []).some((c) => c.author?.name && norm(c.author.name) === author),
        );
        out.set(b.id, hit ? pickSeries(hit.book_series) : null);
      }),
  );
  return out;
}

/** Look up and save the series of these catalog books (those without one). Returns how many were found. */
export async function fillBookSeries(bookIds: readonly string[]): Promise<number> {
  const key = process.env.HARDCOVER_API_TOKEN?.trim();
  const admin = createAdminClient();
  if (!key || !admin || !bookIds.length) return 0;
  try {
    const since = new Date(Date.now() - RECHECK_MS).toISOString();
    const { data } = await admin
      .from("books")
      .select("id, title, authors, isbn13")
      .in("id", [...new Set(bookIds)].slice(0, MAX_BOOKS))
      .is("series_name", null)
      .or(`series_checked_at.is.null,series_checked_at.lt.${since}`);
    const books = (data ?? []) as CatalogBook[];
    if (!books.length) return 0;
    const found = await lookup(key, books);
    const now = new Date().toISOString();
    let filled = 0;
    await Promise.all(
      books.map(async (b) => {
        const link = found.get(b.id) ?? null;
        const series = link?.series;
        if (series?.name) filled++;
        await admin
          .from("books")
          .update(
            series?.name
              ? {
                  series_name: series.name.trim().slice(0, 300),
                  series_position: link?.position ?? null,
                  series_count: series.primary_books_count || series.books_count || null,
                  series_slug: series.slug && /^[a-z0-9-]{1,200}$/.test(series.slug) ? series.slug : null,
                  hardcover_series_id: String(series.id),
                  series_checked_at: now,
                }
              : { series_checked_at: now },
          )
          .eq("id", b.id)
          .is("series_name", null);
      }),
    );
    return filled;
  } catch (error) {
    console.warn("Series lookup failed", (error as Error).message);
    return 0;
  }
}

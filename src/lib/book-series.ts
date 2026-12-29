import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { unstable_cache } from "next/cache";
import { after } from "next/server";
import { booksOut, pickSeries, titleSpellings, type HardcoverSeries, type HardcoverSeriesLink } from "@/domain/hardcover";
import { inTime, pause } from "@/domain/wait";
import { audibleProductOrThrow } from "@/lib/audible";
import { call } from "@/lib/hardcover";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Fill in the series of catalog books that don't have one yet, so books of one series can
 * stand together: Hardcover first (the app's own key, HARDCOVER_API_TOKEN), by ISBN, else by
 * exact title and first author; then Audible's public catalog, for a book whose audiobook is
 * known. Two ways in:
 *  - fillBookSeries: the books of a stack that needs a name, while its reader waits;
 *  - catchUpSeries: twice an hour (woken by the database), books on anyone's shelf.
 * Each book is asked about at most once a month (books.series_checked_at), found or not; one
 * nobody could answer for (a timeout) stays due. Only catalog fields are written, with the
 * service role, because readers can't edit the shared catalog. Saving a series also puts
 * copies already read into their reader's stack of it (the books_series_found trigger).
 *
 * How many books a series has is asked separately (countSeries), because it changes: a book
 * counts once it's out. Until then "Book 6 in Dungeon Crawler Carl" has no total.
 */

const RECHECK_MS = 30 * 86_400_000;
const TIMEOUT_MS = 2500;
const MAX_BOOKS = 20;
/** With nobody waiting (the job, or an answer kept for next time) the catalogs get longer. */
const JOB_TIMEOUT_MS = 8000;
const AT_ONCE = 5;

const SERIES = "book_series { position featured series { id name slug } }";

const BY_ISBN = `query SeriesByIsbn($isbns: [String!]!) {
  editions(where: {isbn_13: {_in: $isbns}}, limit: 100) { isbn_13 book { ${SERIES} } }
}`;

const BY_TITLE = `query SeriesByTitle($titles: [String!]!) {
  books(where: {title: {_in: $titles}}, order_by: {users_count: desc}, limit: 5) {
    contributions { author { name } }
    ${SERIES}
  }
}`;

interface CatalogBook {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
  audible_asin: string | null;
}

/** What a catalog said about a book's series, as the columns it's saved in. */
interface FoundSeries {
  series_name: string;
  series_position: number | null;
  series_slug: string | null;
  hardcover_series_id: string | null;
}

const norm = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();

function fromHardcover(link: HardcoverSeriesLink | null): FoundSeries | null {
  const series = link?.series;
  const name = series?.name.trim().slice(0, 300);
  if (!series || !name) return null;
  return {
    series_name: name,
    series_position: link.position ?? null,
    series_slug: series.slug && /^[a-z0-9-]{1,200}$/.test(series.slug) ? series.slug : null,
    hardcover_series_id: String(series.id),
  };
}

async function byIsbn(key: string, books: CatalogBook[], ms: number): Promise<Map<string, FoundSeries>> {
  const out = new Map<string, FoundSeries>();
  const isbns = [...new Set(books.map((b) => b.isbn13).filter((i): i is string => !!i))];
  if (!isbns.length) return out;
  const data = await call<{ editions: { isbn_13: string | null; book: { book_series: HardcoverSeriesLink[] | null } | null }[] }>(
    key,
    BY_ISBN,
    { isbns },
    { timeoutMs: ms },
  );
  for (const e of data.editions ?? []) {
    const series = fromHardcover(pickSeries(e.book?.book_series));
    for (const b of books) if (series && b.isbn13 && b.isbn13 === e.isbn_13 && !out.has(b.id)) out.set(b.id, series);
  }
  return out;
}

async function byTitle(key: string, book: CatalogBook, ms: number): Promise<FoundSeries | null> {
  const data = await call<{ books: { contributions: { author: { name: string } | null }[] | null; book_series: HardcoverSeriesLink[] | null }[] }>(
    key,
    BY_TITLE,
    { titles: titleSpellings(book.title) },
    { timeoutMs: ms },
  );
  const author = book.authors[0] ? norm(book.authors[0]) : null;
  const hit = (data.books ?? []).find(
    (h) => !author || (h.contributions ?? []).some((c) => c.author?.name && norm(c.author.name) === author),
  );
  return hit ? fromHardcover(pickSeries(hit.book_series)) : null;
}

async function fromAudible(asin: string, ms: number): Promise<FoundSeries | null> {
  const product = await audibleProductOrThrow(asin, ms);
  const name = product?.seriesName?.trim();
  if (!product || !name) return null;
  return { series_name: name, series_position: product.seriesPosition, series_slug: null, hardcover_series_id: null };
}

interface Looked {
  checked: number;
  found: number;
  failed: number;
}

/** Looks these books up and saves the answers. A book no catalog answered for isn't marked as checked. */
async function lookUp(admin: SupabaseClient, books: CatalogBook[], ms: number): Promise<Looked> {
  const key = process.env.HARDCOVER_API_TOKEN?.trim();
  const report: Looked = { checked: 0, found: 0, failed: 0 };
  const warn = (error: unknown) => console.warn("Series lookup failed", error instanceof Error ? error.message : error);
  const known = key
    ? await byIsbn(key, books, ms).catch((error) => {
        warn(error);
        return new Map<string, FoundSeries>();
      })
    : new Map<string, FoundSeries>();
  await Promise.all(
    books.map(async (b) => {
      let series = known.get(b.id) ?? null;
      let unanswered = false;
      const ask = async (question: () => Promise<FoundSeries | null>) => {
        if (series) return;
        try {
          series = await question();
        } catch (error) {
          warn(error);
          unanswered = true;
        }
      };
      if (key) await ask(() => byTitle(key, b, ms));
      if (b.audible_asin) await ask(() => fromAudible(b.audible_asin!, ms));
      if (!series && unanswered) {
        report.failed += 1;
        return;
      }
      const { error } = await admin
        .from("books")
        .update({ ...(series ?? {}), series_checked_at: new Date().toISOString() })
        .eq("id", b.id)
        .is("series_name", null);
      if (error) {
        warn(error);
        report.failed += 1;
        return;
      }
      report.checked += 1;
      if (series) report.found += 1;
    }),
  );
  return report;
}

/** Look up and save the series of these catalog books (those without one). Returns how many were found. Never throws. */
export async function fillBookSeries(bookIds: readonly string[]): Promise<number> {
  const admin = createAdminClient();
  if (!admin || !bookIds.length) return 0;
  try {
    const since = new Date(Date.now() - RECHECK_MS).toISOString();
    const { data } = await admin
      .from("books")
      .select("id, title, authors, isbn13, audible_asin")
      .in("id", [...new Set(bookIds)].slice(0, MAX_BOOKS))
      .is("series_name", null)
      .or(`series_checked_at.is.null,series_checked_at.lt.${since}`);
    const books = (data ?? []) as CatalogBook[];
    return books.length ? (await lookUp(admin, books, TIMEOUT_MS)).found : 0;
  } catch (error) {
    console.warn("Series lookup failed", (error as Error).message);
    return 0;
  }
}

const BY_TITLES = BY_TITLE.replace("SeriesByTitle", "SeriesByTitles").replace("limit: 5) {", "limit: 100) { title");

/**
 * Where these books by one author sit in their series, by title as asked, from Hardcover: for
 * the author's page, where most of the books are nobody's yet. One question for the lot, kept
 * for a week. A reader waits `waitMs` for it. A slower answer (an author of comics has many
 * titles that others share, like "Avengers") is still waited for once the page is sent, and
 * kept for the next visit. Empty without a key or an answer: the page then shows the series it knows.
 */
export async function seriesOfTitles(author: string, titles: readonly string[], waitMs = TIMEOUT_MS): Promise<Record<string, { name: string; position: number | null }>> {
  if (!titles.length || !process.env.HARDCOVER_API_TOKEN?.trim()) return {};
  const asked = askSeriesOfTitles(author, [...titles].sort()).catch((error) => {
    console.warn("Series lookup failed", error instanceof Error ? error.message : error);
    return {};
  });
  const found = await inTime(asked, waitMs, null);
  if (found) return found;
  after(() => asked);
  return {};
}

const askSeriesOfTitles = unstable_cache(
  async (author: string, titles: string[]) => {
    const spellings = new Map(titles.flatMap((t) => titleSpellings(t).map((s) => [s, t] as const)));
    const data = await call<{ books: { title: string; contributions: { author: { name: string } | null }[] | null; book_series: HardcoverSeriesLink[] | null }[] }>(
      process.env.HARDCOVER_API_TOKEN!.trim(),
      BY_TITLES,
      { titles: [...spellings.keys()] },
      { timeoutMs: JOB_TIMEOUT_MS },
    );
    const out: Record<string, { name: string; position: number | null }> = {};
    for (const book of data.books ?? []) {
      const title = spellings.get(book.title);
      if (!title || out[title] || !(book.contributions ?? []).some((c) => c.author?.name && norm(c.author.name) === norm(author))) continue;
      const series = fromHardcover(pickSeries(book.book_series));
      if (series) out[title] = { name: series.series_name, position: series.series_position };
    }
    return out;
  },
  ["series-of-titles-v1"],
  { revalidate: 7 * 86_400 },
);

const SERIES_AT_ONCE = 25;

const BOOKS_OUT = `query SeriesBooksOut($ids: [Int!]!) {
  series(where: {id: {_in: $ids}}, limit: ${SERIES_AT_ONCE}) {
    id books_count primary_books_count
    book_series(where: {book: {canonical_id: {_is_null: true}}}) { position book { release_date release_year } }
  }
}`;

/**
 * Counts the books that are out in the series nobody has counted for a week, or that got a new
 * book in the catalog, in one question. Returns how many were counted. Never throws.
 */
async function countSeries(admin: SupabaseClient): Promise<number> {
  const key = process.env.HARDCOVER_API_TOKEN?.trim();
  if (!key) return 0;
  try {
    const { data: due, error } = await admin.rpc("series_to_count", { p_limit: SERIES_AT_ONCE });
    if (error) throw new Error(error.message);
    const ids = ((due ?? []) as { hardcover_series_id: string }[]).map((s) => s.hardcover_series_id);
    if (!ids.length) return 0;
    const answer = await call<{ series: HardcoverSeries[] }>(key, BOOKS_OUT, { ids: ids.map(Number) }, { timeoutMs: JOB_TIMEOUT_MS });
    const today = new Date().toISOString().slice(0, 10);
    const counts = new Map((answer.series ?? []).map((s) => [String(s.id), booksOut(s, today)]));
    // A series Hardcover no longer has keeps the number it had.
    const { error: failed } = await admin.rpc("save_series_counts", {
      p_counts: ids.map((id) => ({ id, known: counts.has(id), books_out: counts.get(id) ?? null })),
    });
    if (failed) throw new Error(failed.message);
    return counts.size;
  } catch (error) {
    console.warn("Counting series failed", error instanceof Error ? error.message : error);
    return 0;
  }
}

export interface SeriesCatchUp extends Looked {
  configured: boolean;
  /** Series whose books were counted. */
  counted: number;
}

/**
 * The job: up to `limit` books, a few at a time with a pause between (Hardcover takes 60
 * questions a minute from us, covers included), until `budgetMs` runs out or two groups
 * in a row go unanswered. The next run picks up where this one stopped. Then it counts series,
 * the ones it just found included.
 */
export async function catchUpSeries({ budgetMs = 45_000, limit = 40 } = {}): Promise<SeriesCatchUp> {
  const admin = createAdminClient();
  const report: SeriesCatchUp = { configured: !!admin, checked: 0, found: 0, failed: 0, counted: 0 };
  if (!admin) return report;

  const { data, error } = await admin.rpc("series_catch_up_batch", { p_limit: limit });
  if (error) {
    console.error("series_catch_up_batch failed", error.message);
    return report;
  }
  const books = (data ?? []) as CatalogBook[];
  const started = Date.now();
  let unanswered = 0;
  for (let i = 0; i < books.length && unanswered < 2 && Date.now() - started < budgetMs; i += AT_ONCE) {
    if (i > 0) await pause(1000);
    const group = await lookUp(admin, books.slice(i, i + AT_ONCE), JOB_TIMEOUT_MS);
    report.checked += group.checked;
    report.found += group.found;
    report.failed += group.failed;
    unanswered = group.checked === 0 ? unanswered + 1 : 0;
  }
  report.counted = await countSeries(admin);
  return report;
}

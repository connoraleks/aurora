import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { genreLookupQueries, genresFromSubjects } from "@/domain/genres";
import { inBackground, openLibraryJson } from "@/lib/open-library";
import { saveToCatalog } from "@/lib/catalog-writes";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Giving the books in people's libraries a genre, for "Arrange by Genre". A book's genres are
 * normally looked up the first time someone opens it or Discover; most books in a library
 * never were. Two ways to catch up:
 *  - fillLibraryGenres: for the reader who is looking at their Library by genre right now,
 *    a few books at a time (their own books, read as them; the server saves what it finds);
 *  - catchUpGenres: an hourly job (woken by the database) that works through everyone's books politely.
 */

interface GenrelessBook {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
  open_library_id: string | null;
}

const WEEK = 7 * 86_400;

/** Open Library's subjects for a book as genre slugs (none when it has no subjects). Throws when it can't be reached. */
async function lookUpGenres(book: GenrelessBook): Promise<string[]> {
  for (const q of genreLookupQueries(book)) {
    const params = new URLSearchParams({ q, fields: "key,subject", limit: "1" });
    const json = (await openLibraryJson(`https://openlibrary.org/search.json?${params}`, { timeoutMs: 6000, revalidate: WEEK })) as {
      docs?: { subject?: unknown }[];
    };
    const doc = json.docs?.[0];
    if (doc) return genresFromSubjects(doc.subject);
  }
  return [];
}

export interface GenreFill {
  /** Books looked up this time (with or without a genre found). */
  checked: number;
  /** Of those, the ones that got a genre. */
  found: number;
  /** Books of the reader's still never looked up. */
  remaining: number;
}

/** As many lookups as Open Library takes from us at once (see MAX_ACTIVE in open-library.ts). */
const AT_ONCE = 4;

/**
 * Looks up genres for up to `limit` of the reader's books that were never looked up, and
 * saves them on the catalog (once per book, for everyone). A book whose lookup fails stays
 * for the next call.
 */
export async function fillLibraryGenres(supabase: SupabaseClient, userId: string, limit = 16): Promise<GenreFill> {
  const { data, count, error } = await supabase
    .from("user_books")
    .select("book:books!inner(id, title, authors, isbn13, open_library_id)", { count: "exact" })
    .eq("user_id", userId)
    .is("book.subjects_checked_at", null)
    .is("book.comic_kind", null)
    .eq("book.subjects", "{}")
    .limit(limit);
  if (error) {
    console.warn("Genres: listing the library failed", error.message);
    return { checked: 0, found: 0, remaining: 0 };
  }
  const books = ((data ?? []) as unknown as { book: GenrelessBook }[]).map((row) => row.book);
  let checked = 0;
  let found = 0;
  for (let i = 0; i < books.length; i += AT_ONCE) {
    await Promise.all(
      books.slice(i, i + AT_ONCE).map(async (book) => {
        try {
          const genres = await lookUpGenres(book);
          if (!(await saveToCatalog("set_book_subjects", { p_book: book.id, p_subjects: genres }))) return;
          checked += 1;
          if (genres.length > 0) found += 1;
        } catch (e) {
          console.warn("Genres: lookup failed", e);
        }
      }),
    );
  }
  return { checked, found, remaining: Math.max(0, (count ?? books.length) - checked) };
}

export interface GenreCatchUp {
  configured: boolean;
  checked: number;
  found: number;
  failed: number;
}

/** A refusal that trying again won't change (a query Open Library can't parse), unlike a timeout or "slow down". */
const permanent = (e: unknown) => e instanceof Error && /responded 4\d\d/.test(e.message) && !/responded 429/.test(e.message);

/**
 * The hourly job: works through books on someone's shelf that have no genres, one request
 * at a time behind readers' own lookups, until `budgetMs` runs out, nothing is left, or Open
 * Library keeps failing (then the next run picks up where this one stopped).
 */
export async function catchUpGenres({ budgetMs = 45_000 } = {}): Promise<GenreCatchUp> {
  const admin = createAdminClient();
  const report: GenreCatchUp = { configured: !!admin, checked: 0, found: 0, failed: 0 };
  if (!admin) return report;

  const started = Date.now();
  const tried = new Set<string>();
  let failuresInARow = 0;
  while (Date.now() - started < budgetMs && failuresInARow < 3) {
    const { data, error } = await admin.rpc("genre_catch_up_batch", { p_limit: 40 });
    if (error) {
      console.error("genre_catch_up_batch failed", error.message);
      break;
    }
    const batch = ((data ?? []) as GenrelessBook[]).filter((b) => !tried.has(b.id));
    if (batch.length === 0) break;
    for (const book of batch) {
      if (Date.now() - started >= budgetMs || failuresInARow >= 3) break;
      tried.add(book.id);
      let genres: string[] | null = null;
      try {
        genres = await inBackground(() => lookUpGenres(book));
        failuresInARow = 0;
      } catch (e) {
        report.failed += 1;
        // A lookup that can never work counts as "none found", so it doesn't hold up the rest.
        if (permanent(e)) genres = [];
        else failuresInARow += 1;
      }
      if (!genres) continue;
      const { error: failed } = await admin.rpc("genre_catch_up_save", { p_book: book.id, p_subjects: genres });
      if (failed) {
        console.error("genre_catch_up_save failed", failed.message);
        continue;
      }
      report.checked += 1;
      if (genres.length > 0) report.found += 1;
    }
  }
  return report;
}

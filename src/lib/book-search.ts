import "server-only";

import { isoLanguage } from "@/domain/covers";
import { workForReader } from "@/lib/covers";
import type { SupabaseClient } from "@supabase/supabase-js";
import {
  addHardcoverReaders,
  cleanSearchResults,
  correctedQuery,
  openLibraryPopularity,
  parseGoogleBooks,
  parseOpenLibrary,
  type BookCandidate,
  type KnownBook,
  type Popularity,
} from "@/domain/book-search";
import { hardcoverBookSearch } from "@/lib/hardcover-search";

const TIMEOUT_MS = 6000;
const OPEN_LIBRARY_FIELDS =
  "key,title,subtitle,author_name,first_publish_year,isbn,cover_i,number_of_pages_median," +
  // How many readers shelved the work: ranks the well-known book first and spots stray copies.
  "edition_count,readinglog_count," +
  "editions,editions.key,editions.title,editions.cover_i,editions.language,editions.isbn,editions.publisher";

async function getJson(url: string): Promise<unknown> {
  const res = await fetch(url, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Accept: "application/json", "User-Agent": "Aurora/0.1 (book club app)" },
    // Book metadata barely changes; cache identical searches for a day.
    next: { revalidate: 86_400 },
  });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

/** Looks up which raw results are already in Book Worms (see knownBooks). */
type KnownLookup = (candidates: readonly BookCandidate[]) => Promise<Map<string, KnownBook>>;

async function openLibrarySearch(q: string, limit: number, lang: string) {
  // Ask for more than we show: summaries and stray copies are removed before the cut.
  const params = new URLSearchParams({ q, limit: String(Math.min(24, limit * 2)), fields: OPEN_LIBRARY_FIELDS, lang: isoLanguage(lang) });
  const json = await getJson(`https://openlibrary.org/search.json?${params}`);
  return { results: parseOpenLibrary(json, lang), popularity: openLibraryPopularity(json) };
}

/**
 * Search Open Library first (free, no key) and fall back to Google Books, as the old app did.
 * Set GOOGLE_BOOKS_API_KEY to give Google Books its own quota; without it the shared
 * anonymous quota is often exhausted.
 *
 * Results are cross-checked before they're shown (cleanSearchResults): against Hardcover's
 * search (which book readers actually shelve, and what a typo meant) and, with `known`,
 * against the books the reader, their friends and clubs already have.
 */
export async function searchBooks(
  query: string,
  limit = 12,
  lang = "eng",
  options: { enrich?: boolean; crossCheck?: boolean; known?: KnownLookup } = {},
): Promise<BookCandidate[]> {
  let q = query.trim().slice(0, 200);
  if (q.length < 2) return [];

  // Alongside the catalog search, not after it.
  const hardcover = options.crossCheck === false ? Promise.resolve([]) : hardcoverBookSearch(q);

  let results: BookCandidate[] = [];
  let popularity = new Map<string, Popularity>();
  try {
    ({ results, popularity } = await openLibrarySearch(q, limit, lang));
  } catch (error) {
    console.warn("Open Library search failed", error);
  }

  const hits = await hardcover;
  // Nothing matched what was typed ("hary poter"): search again for what Hardcover thinks was meant.
  const meant = correctedQuery(q, results, popularity, hits);
  if (meant) {
    try {
      const again = await openLibrarySearch(meant, limit, lang);
      if (again.results.length) {
        ({ results, popularity } = again);
        q = meant;
      }
    } catch (error) {
      console.warn("Open Library search failed", error);
    }
  }

  if (results.length < 3) {
    try {
      const params = new URLSearchParams({
        q,
        maxResults: String(Math.min(limit, 20)),
        printType: "books",
        langRestrict: isoLanguage(lang),
      });
      const key = process.env.GOOGLE_BOOKS_API_KEY;
      if (key) params.set("key", key);
      results.push(...parseGoogleBooks(await getJson(`https://www.googleapis.com/books/v1/volumes?${params}`), lang));
    } catch (error) {
      console.warn("Google Books search failed", error);
    }
  }

  addHardcoverReaders(results, popularity, hits);
  const known = options.known ? await options.known(results).catch(() => new Map<string, KnownBook>()) : undefined;
  const list = cleanSearchResults(q, results, { popularity, known, limit });
  if (options.enrich === false) return list;
  await Promise.all(list.slice(0, ENRICH).map((c) => enrich(c, lang)));
  return list;
}

/**
 * Which of these search results are already in Book Worms, as this reader sees them: on their
 * own shelf, or on the shelf of someone they can see (friends, club members; RLS decides).
 * Keyed as candidateKeys() does. Lets search tag them and keep everyone on the same book.
 */
export async function knownBooks(supabase: SupabaseClient, userId: string, candidates: readonly BookCandidate[]): Promise<Map<string, KnownBook>> {
  const out = new Map<string, KnownBook>();
  const olIds = [...new Set(candidates.flatMap((c) => (c.openLibraryId && /^OL\d+W$/.test(c.openLibraryId) ? [c.openLibraryId] : [])))];
  const isbns = [...new Set(candidates.flatMap((c) => (c.isbn13 && /^\d{13}$/.test(c.isbn13) ? [c.isbn13] : [])))];
  if (!olIds.length && !isbns.length) return out;

  type Row = { id: string; open_library_id: string | null; isbn13: string | null };
  const lookups = [
    olIds.length ? supabase.from("books").select("id, open_library_id, isbn13").in("open_library_id", olIds) : null,
    isbns.length ? supabase.from("books").select("id, open_library_id, isbn13").in("isbn13", isbns) : null,
  ].filter((x) => x !== null);
  const books = new Map<string, Row>();
  for (const { data } of await Promise.all(lookups)) for (const b of (data ?? []) as Row[]) books.set(b.id, b);
  if (!books.size) return out;

  const { data: shelves } = await supabase.from("user_books").select("book_id, user_id, status").in("book_id", [...books.keys()]).limit(1000);
  const byBook = new Map<string, KnownBook>();
  for (const row of (shelves ?? []) as { book_id: string; user_id: string; status: string }[]) {
    const k = byBook.get(row.book_id) ?? { shelf: null, readers: 0 };
    if (row.user_id === userId) k.shelf = row.status;
    else k.readers += 1;
    byBook.set(row.book_id, k);
  }
  // Only books someone the reader can see has: a record nobody visible shelved earns no tag.
  for (const [id, k] of byBook) {
    const b = books.get(id)!;
    if (b.open_library_id) out.set(`ol:${b.open_library_id}`, k);
    if (b.isbn13) out.set(`isbn:${b.isbn13}`, k);
  }
  return out;
}

// Search results get the same edition pick as books already on shelves, so the cover and
// title you add are the ones you keep. Only the top few, and never slower than this.
const ENRICH = 6;
const ENRICH_MS = 3500;

async function enrich(c: BookCandidate, lang: string) {
  if (!c.openLibraryId) return;
  try {
    const r = await Promise.race([
      workForReader(c.openLibraryId, lang, c.title),
      new Promise<null>((resolve) => setTimeout(() => resolve(null), ENRICH_MS)),
    ]);
    if (!r) return;
    if (r.localTitle) c.title = r.localTitle.slice(0, 500);
    if (r.coverUrl) c.coverUrl = r.coverUrl;
    if (r.isbn13 && !c.isbn13) c.isbn13 = r.isbn13;
  } catch {
    // Keep what search returned.
  }
}

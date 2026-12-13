import "server-only";

import { isoLanguage } from "@/domain/covers";
import { workForReader } from "@/lib/covers";
import {
  cleanSearchResults,
  openLibraryPopularity,
  parseGoogleBooks,
  parseOpenLibrary,
  type BookCandidate,
  type Popularity,
} from "@/domain/book-search";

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

/**
 * Search Open Library first (free, no key) and fall back to Google Books, as the old app did.
 * Set GOOGLE_BOOKS_API_KEY to give Google Books its own quota; without it the shared
 * anonymous quota is often exhausted.
 */
export async function searchBooks(query: string, limit = 12, lang = "eng", options: { enrich?: boolean } = {}): Promise<BookCandidate[]> {
  const q = query.trim().slice(0, 200);
  if (q.length < 2) return [];

  const results: BookCandidate[] = [];
  let popularity = new Map<string, Popularity>();
  try {
    // Ask for more than we show: summaries and stray copies are removed before the cut.
    const fetchLimit = Math.min(24, limit * 2);
    const params = new URLSearchParams({ q, limit: String(fetchLimit), fields: OPEN_LIBRARY_FIELDS, lang: isoLanguage(lang) });
    const json = await getJson(`https://openlibrary.org/search.json?${params}`);
    results.push(...parseOpenLibrary(json, lang));
    popularity = openLibraryPopularity(json);
  } catch (error) {
    console.warn("Open Library search failed", error);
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

  const list = cleanSearchResults(q, results, popularity, limit);
  if (options.enrich === false) return list;
  await Promise.all(list.slice(0, ENRICH).map((c) => enrich(c, lang)));
  return list;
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

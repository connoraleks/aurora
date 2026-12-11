import "server-only";

import { isoLanguage } from "@/domain/covers";
import { dedupeCandidates, parseGoogleBooks, parseOpenLibrary, type BookCandidate } from "@/domain/book-search";

const TIMEOUT_MS = 6000;
const OPEN_LIBRARY_FIELDS =
  "key,title,subtitle,author_name,first_publish_year,isbn,cover_i,number_of_pages_median," +
  "editions,editions.key,editions.cover_i,editions.language,editions.isbn,editions.publisher";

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
export async function searchBooks(query: string, limit = 12, lang = "eng"): Promise<BookCandidate[]> {
  const q = query.trim().slice(0, 200);
  if (q.length < 2) return [];

  const results: BookCandidate[] = [];
  try {
    const params = new URLSearchParams({ q, limit: String(limit), fields: OPEN_LIBRARY_FIELDS, lang: isoLanguage(lang) });
    results.push(...parseOpenLibrary(await getJson(`https://openlibrary.org/search.json?${params}`), lang));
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
      results.push(...parseGoogleBooks(await getJson(`https://www.googleapis.com/books/v1/volumes?${params}`)));
    } catch (error) {
      console.warn("Google Books search failed", error);
    }
  }

  return dedupeCandidates(results).slice(0, limit);
}

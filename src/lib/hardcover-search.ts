import "server-only";

import { parseHardcoverSearch, type HardcoverHit } from "@/domain/book-search";
import { call } from "@/lib/hardcover";

/**
 * Hardcover's book search, as a second opinion for ours: it forgives typos and knows which
 * book readers actually shelve. Uses the app's own key (HARDCOVER_API_TOKEN); without one, or
 * when Hardcover is slow or down, search carries on with Open Library alone.
 * Only aggregate catalog data is read (titles, ISBNs, reader counts), as Hardcover allows.
 */

// Search-as-you-type: a slow answer is dropped rather than waited for (Hardcover caps search at 2s).
const TIMEOUT_MS = 1500;
const DAY_MS = 86_400_000;
const MAX_CACHE = 2000;
const cache = new Map<string, { at: number; hits: HardcoverHit[] }>();

export async function hardcoverBookSearch(query: string): Promise<HardcoverHit[]> {
  const key = process.env.HARDCOVER_API_TOKEN?.trim();
  const q = query.trim().toLowerCase().slice(0, 200);
  if (!key || q.length < 2) return [];
  const cached = cache.get(q);
  if (cached && Date.now() - cached.at < DAY_MS) return cached.hits;
  try {
    // The search term goes in as a GraphQL string literal (JSON's escaping is GraphQL's).
    const gql = `query BookSearch { search(query: ${JSON.stringify(q)}, query_type: "Book", per_page: 8, page: 1) { results } }`;
    const data = await Promise.race([
      call<{ search: { results: unknown } | null }>(key, gql),
      new Promise<never>((_, reject) => setTimeout(() => reject(new Error("timeout")), TIMEOUT_MS)),
    ]);
    const hits = parseHardcoverSearch(data.search?.results);
    if (cache.size > MAX_CACHE) cache.clear();
    cache.set(q, { at: Date.now(), hits });
    return hits;
  } catch (error) {
    console.warn("Hardcover book search failed", (error as Error).message);
    return [];
  }
}

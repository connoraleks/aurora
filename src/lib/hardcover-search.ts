import "server-only";

import { parseHardcoverSearch, type HardcoverHit } from "@/domain/book-search";
import { parseHardcoverSeries, type SeriesResult } from "@/domain/series-search";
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
const cache = new Map<string, { at: number; documents: unknown }>();

/** What Hardcover's search says about these words; null without a key or an answer. */
async function ask(kind: "Book" | "Series", query: string): Promise<unknown> {
  const key = process.env.HARDCOVER_API_TOKEN?.trim();
  const q = query.trim().toLowerCase().slice(0, 200);
  if (!key || q.length < 2) return null;
  const cached = cache.get(`${kind}:${q}`);
  if (cached && Date.now() - cached.at < DAY_MS) return cached.documents;
  try {
    // The search term goes in as a GraphQL string literal (JSON's escaping is GraphQL's).
    const gql = `query ${kind}Search { search(query: ${JSON.stringify(q)}, query_type: "${kind}", per_page: 8, page: 1) { results } }`;
    const data = await call<{ search: { results: unknown } | null }>(key, gql, {}, { timeoutMs: TIMEOUT_MS });
    const documents = data.search?.results ?? null;
    if (cache.size > MAX_CACHE) cache.clear();
    cache.set(`${kind}:${q}`, { at: Date.now(), documents });
    return documents;
  } catch (error) {
    console.warn(`Hardcover ${kind.toLowerCase()} search failed`, (error as Error).message);
    return null;
  }
}

export async function hardcoverBookSearch(query: string): Promise<HardcoverHit[]> {
  return parseHardcoverSearch(await ask("Book", query));
}

/** Series by name, the most read first: it knows ones no other catalog of ours files as a series. */
export async function hardcoverSeriesSearch(query: string): Promise<SeriesResult[]> {
  return parseHardcoverSeries(await ask("Series", query));
}

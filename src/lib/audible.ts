import "server-only";

import { ASIN, parseAudibleCatalog, parseAudibleProduct, parseAudnexusChapters, type AudibleCandidate, type AudibleChapters, type AudibleProduct } from "@/domain/audible";
import { catalogUserAgent } from "@/lib/open-library";

const TIMEOUT_MS = 8000;

async function getJson(url: string): Promise<unknown> {
  const res = await fetch(url, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
    next: { revalidate: 86_400 },
  });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

/** Audible's public catalog search (no account). */
export async function searchAudible(keywords: string): Promise<AudibleCandidate[]> {
  const q = keywords.trim().slice(0, 200);
  if (q.length < 2) return [];
  const params = new URLSearchParams({
    keywords: q,
    num_results: "8",
    products_sort_by: "Relevance",
    response_groups: "contributors,product_attrs,media",
  });
  try {
    return parseAudibleCatalog(await getJson(`https://api.audible.com/1.0/catalog/products?${params}`));
  } catch (error) {
    console.warn("Audible search failed", error);
    return [];
  }
}

/** Chapter start times for an Audible ASIN, from Audnexus (what Audiobookshelf uses). */
export async function fetchAudibleChapters(asin: string): Promise<AudibleChapters | null> {
  try {
    return parseAudnexusChapters(await getJson(`https://api.audnex.us/books/${encodeURIComponent(asin)}/chapters?region=us`));
  } catch (error) {
    console.warn("Audnexus chapters failed", error);
    return null;
  }
}

/** A title's author, series and length by ASIN, from Audible's public catalog (no account). */
export async function audibleProduct(asin: string): Promise<AudibleProduct | null> {
  if (!ASIN.test(asin)) return null;
  const params = new URLSearchParams({ response_groups: "contributors,product_attrs,series" });
  try {
    return parseAudibleProduct(await getJson(`https://api.audible.com/1.0/catalog/products/${asin}?${params}`));
  } catch (error) {
    console.warn("Audible product lookup failed", error);
    return null;
  }
}

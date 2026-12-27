import "server-only";

import { ASIN, parseAudibleCatalog, parseAudibleProduct, parseAudnexusChapters, type AudibleCandidate, type AudibleChapters, type AudibleProduct } from "@/domain/audible";
import { catalogUserAgent } from "@/lib/open-library";

const TIMEOUT_MS = 8000;

async function getJson(url: string, timeoutMs = TIMEOUT_MS): Promise<unknown> {
  const res = await fetch(url, {
    signal: AbortSignal.timeout(timeoutMs),
    headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
    next: { revalidate: 86_400 },
  });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

/** Audible's public catalog search (no account). Throws when Audible can't be reached. */
export async function searchAudibleOrThrow(keywords: string): Promise<AudibleCandidate[]> {
  const q = keywords.trim().slice(0, 200);
  if (q.length < 2) return [];
  const params = new URLSearchParams({
    keywords: q,
    num_results: "8",
    products_sort_by: "Relevance",
    response_groups: "contributors,product_attrs,media",
  });
  return parseAudibleCatalog(await getJson(`https://api.audible.com/1.0/catalog/products?${params}`));
}

/** Audible's public catalog search (no account); nothing when it can't be reached. */
export async function searchAudible(keywords: string): Promise<AudibleCandidate[]> {
  try {
    return await searchAudibleOrThrow(keywords);
  } catch (error) {
    console.warn("Audible search failed", error);
    return [];
  }
}

/**
 * Chapter start times for an Audible ASIN, from Audnexus (what Audiobookshelf uses). Null
 * when Audnexus has none for it; throws when it can't be reached.
 */
export async function fetchAudibleChaptersOrThrow(asin: string): Promise<AudibleChapters | null> {
  try {
    return parseAudnexusChapters(await getJson(`https://api.audnex.us/books/${encodeURIComponent(asin)}/chapters?region=us`));
  } catch (error) {
    if (error instanceof Error && /responded 40[04]/.test(error.message)) return null;
    throw error;
  }
}

/** Chapter start times for an Audible ASIN, from Audnexus (what Audiobookshelf uses). */
export async function fetchAudibleChapters(asin: string): Promise<AudibleChapters | null> {
  try {
    return await fetchAudibleChaptersOrThrow(asin);
  } catch (error) {
    console.warn("Audnexus chapters failed", error);
    return null;
  }
}

/**
 * A title's author, series and length by ASIN, from Audible's public catalog (no account).
 * Null when it has no such title; throws when Audible can't be reached.
 */
export async function audibleProductOrThrow(asin: string, timeoutMs?: number): Promise<AudibleProduct | null> {
  if (!ASIN.test(asin)) return null;
  const params = new URLSearchParams({ response_groups: "contributors,product_attrs,series" });
  try {
    return parseAudibleProduct(await getJson(`https://api.audible.com/1.0/catalog/products/${asin}?${params}`, timeoutMs));
  } catch (error) {
    if (error instanceof Error && /responded 40[04]/.test(error.message)) return null;
    throw error;
  }
}

/** A title's author, series and length by ASIN; null when Audible can't be reached. */
export async function audibleProduct(asin: string): Promise<AudibleProduct | null> {
  try {
    return await audibleProductOrThrow(asin);
  } catch (error) {
    console.warn("Audible product lookup failed", error);
    return null;
  }
}

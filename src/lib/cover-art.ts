import "server-only";

import sharp from "sharp";
import { unstable_cache } from "next/cache";
import {
  COMPARE_HEIGHT,
  COMPARE_WIDTH,
  LARGE_ENOUGH,
  SAME_ART_ACROSS_EDITIONS,
  SAME_PICTURE,
  hardcoverCandidates,
  isBigger,
  originalArt,
  pictureDifference,
  sameShape,
  type CoverArt,
} from "@/domain/cover-art";
import { coverUrlForId, isbn10to13 } from "@/domain/covers";
import { call } from "@/lib/hardcover";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";

/**
 * The biggest art we can find for one Open Library cover, for big displays. See
 * src/domain/cover-art.ts for the rules. Lookups are cached for 30 days across requests.
 */

const DAY_S = 86_400;
const TIMEOUT_MS = 5000;

const QUERY = `query EditionImage($isbn: String!) {
  editions(where: {isbn_13: {_eq: $isbn}}, limit: 5) {
    image { url width height }
  }
}`;

const hardcoverToken = () => process.env.HARDCOVER_API_TOKEN?.trim() || null;

/** A picture shrunk to 8x12 RGB, for comparing. */
async function thumbprint(url: string): Promise<Uint8Array | null> {
  try {
    const res = await fetch(url, {
      signal: AbortSignal.timeout(TIMEOUT_MS),
      headers: { "User-Agent": catalogUserAgent() },
      cache: "no-store",
    });
    if (!res.ok) return null;
    const input = Buffer.from(await res.arrayBuffer());
    const raw = await sharp(input).removeAlpha().resize(COMPARE_WIDTH, COMPARE_HEIGHT, { fit: "fill" }).raw().toBuffer();
    return new Uint8Array(raw);
  } catch {
    return null;
  }
}

/** The ISBN-13 of the edition a cover was uploaded for, when Open Library knows it. */
async function editionIsbn(olid: unknown): Promise<string | null> {
  if (typeof olid !== "string" || !/^OL\d+M$/.test(olid)) return null;
  try {
    const edition = (await openLibraryJson(`https://openlibrary.org/books/${olid}.json`, { revalidate: 30 * DAY_S })) as {
      isbn_13?: unknown[];
      isbn_10?: unknown[];
    };
    const i13 = edition.isbn_13?.find((i): i is string => typeof i === "string" && /^\d{13}$/.test(i.replace(/-/g, "")));
    if (i13) return i13.replace(/-/g, "");
    const i10 = edition.isbn_10?.find((i): i is string => typeof i === "string");
    return isbn10to13(i10);
  } catch {
    return null;
  }
}

async function hardcoverArt(isbn: string): Promise<CoverArt[]> {
  const token = hardcoverToken();
  if (!token) return [];
  try {
    const data = await call<{ editions: { image: { url: unknown; width: unknown; height: unknown } | null }[] }>(
      token,
      QUERY,
      { isbn },
      { timeoutMs: TIMEOUT_MS },
    );
    return hardcoverCandidates(data.editions);
  } catch (error) {
    // Thrown, not cached: the next request tries again.
    console.warn("Hardcover cover art failed", (error as Error).message);
    throw error;
  }
}

export async function findLargeCoverArt(coverId: number): Promise<CoverArt | null> {
  type Meta = { width?: unknown; height?: unknown; olid?: unknown } | null;
  let meta: Meta;
  try {
    meta = (await openLibraryJson(`https://covers.openlibrary.org/b/id/${coverId}.json`, { revalidate: 30 * DAY_S })) as Meta;
  } catch (error) {
    // No such cover: remember that. Anything else (slow, throttled) throws so it isn't cached.
    if (/responded 404/.test((error as Error).message)) return null;
    throw error;
  }
  const original = originalArt(coverId, meta);
  if (!original || original.height >= LARGE_ENOUGH) return original;

  const isbn = await editionIsbn(meta?.olid);
  if (!isbn) return original;
  const candidates = (await hardcoverArt(isbn)).filter((c) => isBigger(c, original) && sameShape(c, original));
  if (!candidates.length) return original;

  // Only the same picture: a reader's chosen edition art is never swapped for another design.
  const mine = await thumbprint(coverUrlForId(coverId, "M"));
  if (!mine) return original;
  for (const candidate of candidates.slice(0, 2)) {
    const theirs = await thumbprint(candidate.url);
    if (theirs && pictureDifference(mine, theirs) < SAME_PICTURE) return candidate;
  }
  return original;
}

/**
 * The first of `candidates` (Open Library covers of the book's other editions) that is the same
 * art as this cover, in a bigger size. Null when there's none, or when a picture can't be read.
 */
export async function biggerCopyOf(
  cover: { id: number; width: number; height: number },
  candidates: { id: number; width: number; height: number }[],
): Promise<number | null> {
  const bigger = candidates.filter((c) => isBigger(c, cover) && sameShape(c, cover));
  if (!bigger.length) return null;
  const [mine, ...theirs] = await Promise.all([cover, ...bigger].map((c) => thumbprint(coverUrlForId(c.id, "M"))));
  if (!mine) return null;
  const at = theirs.findIndex((t) => t && pictureDifference(mine, t) < SAME_ART_ACROSS_EDITIONS);
  return at < 0 ? null : bigger[at].id;
}

/** findLargeCoverArt, cached for 30 days (a cover's art doesn't change). Throws when a source is down. */
export const largeCoverArt = unstable_cache(findLargeCoverArt, ["large-cover-art-v1"], { revalidate: 30 * DAY_S });

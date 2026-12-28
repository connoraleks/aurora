/**
 * Sharper cover art for big displays (widgets, the book page, the reader's full-screen cover).
 *
 * Covers are stored as Open Library "-L" images, which top out around 330x500. Bigger art for
 * the SAME edition can come from Open Library's original upload (often 2-3x larger, never
 * smaller) or from Hardcover's image for that edition's ISBN. A swap is only allowed when
 * it's the same picture, so a reader's chosen edition art is never replaced by another
 * design. Pure functions here; fetching is in src/lib/cover-art.ts.
 */

export type ArtSource = "openlibrary" | "hardcover";

export interface CoverArt {
  url: string;
  width: number;
  height: number;
  source: ArtSource;
}

/** Tall enough for the biggest place a cover is drawn (the Cover widget's tall tile). */
export const LARGE_ENOUGH = 1000;
/** A candidate must be this much taller to be worth a swap. */
export const MIN_GAIN = 1.4;
/** Stores trim covers differently; shapes (width / height) within this count as the same. */
export const MAX_SHAPE_DIFFERENCE = 0.12;
/** Mean colour difference (0-1) at 8x12 pixels below which two covers are the same picture. */
export const SAME_PICTURE = 0.12;
/**
 * The same for two editions of one book, which may well have different designs: stricter, as
 * nothing else says the pictures belong together. Of 161 covers in our catalog, the closest two
 * of different books are 0.051 apart (both nearly black) and only two pairs are under 0.06;
 * Golden Son's hardcover and ebook, the same art with other small print, are 0.04 apart.
 */
export const SAME_ART_ACROSS_EDITIONS = 0.05;
/** The size both pictures are shrunk to before comparing. */
export const COMPARE_WIDTH = 8;
export const COMPARE_HEIGHT = 12;

/** Open Library's original upload for a cover id (no -S/-M/-L suffix). */
export const originalCoverUrl = (coverId: number) => `https://covers.openlibrary.org/b/id/${coverId}.jpg`;

/** Hardcover image URLs we accept (their CDN only). */
export const HARDCOVER_IMAGE = /^https:\/\/assets\.hardcover\.app\/[\w\-./%]+\.(?:jpe?g|png|webp)$/i;

const valid = (n: unknown): n is number => typeof n === "number" && Number.isFinite(n) && n > 0;

export function isBigger(candidate: { height: number }, current: { height: number }): boolean {
  return candidate.height >= current.height * MIN_GAIN;
}

export function sameShape(a: { width: number; height: number }, b: { width: number; height: number }): boolean {
  return Math.abs(a.width / a.height - b.width / b.height) <= MAX_SHAPE_DIFFERENCE;
}

/**
 * Mean absolute difference (0-1) between two same-size raw RGB buffers, or 1 when they
 * can't be compared.
 */
export function pictureDifference(a: Uint8Array, b: Uint8Array): number {
  if (!a.length || a.length !== b.length) return 1;
  let total = 0;
  for (let i = 0; i < a.length; i++) total += Math.abs(a[i] - b[i]);
  return total / a.length / 255;
}

/** Hardcover's images for an ISBN's editions, biggest first, keeping only usable ones. */
export function hardcoverCandidates(
  editions: { image?: { url?: unknown; width?: unknown; height?: unknown } | null }[] | null | undefined,
): CoverArt[] {
  return (editions ?? [])
    .flatMap((e) => {
      const img = e.image;
      if (!img || typeof img.url !== "string" || !HARDCOVER_IMAGE.test(img.url) || !valid(img.width) || !valid(img.height)) return [];
      // Square art is an audiobook tile, not a book cover.
      if (img.width / img.height > 0.85) return [];
      return [{ url: img.url, width: img.width, height: img.height, source: "hardcover" as const }];
    })
    .sort((x, y) => y.height - x.height);
}

/** The Open Library original as art, from the cover's metadata, or null. */
export function originalArt(coverId: number, meta: { width?: unknown; height?: unknown } | null | undefined): CoverArt | null {
  if (!meta || !valid(meta.width) || !valid(meta.height)) return null;
  return { url: originalCoverUrl(coverId), width: meta.width, height: meta.height, source: "openlibrary" };
}

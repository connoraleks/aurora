/**
 * Our own copies of Open Library cover pictures.
 *
 * Covers are still saved everywhere as their Open Library address
 * (https://covers.openlibrary.org/b/id/<id>-L.jpg): that address is how the rest of the app
 * knows which cover it is. When a cover is drawn, the address is swapped for ours,
 * /covers/ol/<id>-L.jpg, which the website serves from its own copy (src/lib/stored-covers.ts).
 * The iPhone app makes the same swap (ios/Aurora/Design/CoverImages.swift).
 */

export type CoverSize = "S" | "M" | "L";

const OPEN_LIBRARY = /^https:\/\/covers\.openlibrary\.org\/b\/id\/(\d{1,12})-([SML])\.jpg$/;
const FILE = /^(\d{1,12})-([SML])\.jpg$/;

/** The path our copy is served at, or the url unchanged when it isn't an Open Library cover. */
export function storedCoverSrc(url: string): string {
  const m = OPEN_LIBRARY.exec(url);
  return m ? `/covers/ol/${m[1]}-${m[2]}.jpg` : url;
}

/**
 * Our bucket copy's public address for an Open Library cover, or null for any other url. Server
 * code that draws pictures (share cards) reads the copy straight from storage: it's quicker than
 * Open Library's hops to the Internet Archive.
 */
export function storedCoverCopyUrl(url: string, supabaseUrl: string | undefined): string | null {
  const m = OPEN_LIBRARY.exec(url);
  if (!m || !supabaseUrl) return null;
  return `${supabaseUrl.replace(/\/+$/, "")}/storage/v1/object/public/catalog-covers/${storedCoverObject(Number(m[1]), m[2] as CoverSize)}`;
}

/** The cover id and size in a /covers/ol/<file> request, or null for anything else. */
export function parseStoredCoverFile(file: string): { id: number; size: CoverSize } | null {
  const m = FILE.exec(file);
  if (!m) return null;
  const id = Number(m[1]);
  return id > 0 ? { id, size: m[2] as CoverSize } : null;
}

/** Where a copy lives in the `catalog-covers` bucket. */
export const storedCoverObject = (id: number, size: CoverSize) => `ol/${id}-${size}.jpg`;

/** The Open Library original, for copying and as the fallback. */
export const openLibraryCoverUrl = (id: number, size: CoverSize) => `https://covers.openlibrary.org/b/id/${id}-${size}.jpg`;

/** A JPEG starts with FF D8 FF. Open Library answers some missing covers with a tiny GIF. */
export function looksLikeJpeg(bytes: Uint8Array): boolean {
  return bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
}

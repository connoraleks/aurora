// Hardcover's catalog, as Book Worms reads it with its own server-side key: series details
// and where a series lives on hardcover.app. Pure, so it's tested without the network.
// (Reading histories come in from Hardcover's CSV export: src/domain/imports.ts.)

export const HARDCOVER_API = "https://api.hardcover.app/v1/graphql";

export interface HardcoverSeriesLink {
  position: number | null;
  featured?: boolean | null;
  series: { id: number; name: string; slug: string | null; books_count: number | null; primary_books_count: number | null } | null;
}

/** The series to show: the one Hardcover features, else the first with a position. */
export function pickSeries(links: readonly HardcoverSeriesLink[] | null | undefined): HardcoverSeriesLink | null {
  const usable = (links ?? []).filter((l) => l.series?.name);
  return usable.find((l) => l.featured) ?? usable.find((l) => l.position != null) ?? usable[0] ?? null;
}

/**
 * The ways a title may be written on Hardcover, which is asked for exact titles: with either
 * apostrophe ("The Butcher’s Masquerade", "The Butcher's Masquerade"), and without a series
 * note at the end ("Words of Radiance (The Stormlight Archive, #2)").
 */
export function titleSpellings(title: string): string[] {
  const whole = title.trim();
  const bare = whole.replace(/\s*[(\[][^()[\]]*[)\]]\s*$/, "").trim();
  return [...new Set([whole, bare].filter(Boolean).flatMap((t) => [t, t.replace(/[’‘ʼ]/g, "'"), t.replace(/['‘ʼ]/g, "’")]))];
}

/** "Book 3 of 9 in Sherlock Holmes", "Book 2.5 in Discworld", or null. */
export function describeSeries(book: { series_name: string | null; series_position: number | string | null; series_count: number | null }): string | null {
  if (!book.series_name) return null;
  const position = book.series_position == null ? null : Number(book.series_position);
  if (position == null || !Number.isFinite(position) || position <= 0) return `Part of ${book.series_name}`;
  const n = String(position);
  return book.series_count && Number.isInteger(position) && position <= book.series_count
    ? `Book ${n} of ${book.series_count} in ${book.series_name}`
    : `Book ${n} in ${book.series_name}`;
}

export function hardcoverSeriesUrl(slug: string | null): string | null {
  return slug && /^[a-z0-9-]+$/.test(slug) ? `https://hardcover.app/series/${slug}` : null;
}

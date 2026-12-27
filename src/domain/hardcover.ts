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

/** A series as Hardcover lists it, to count the books that are out. */
export interface HardcoverSeries {
  id: number;
  books_count: number | null;
  primary_books_count: number | null;
  book_series: { position: number | null; book: { release_date: string | null; release_year: number | null } | null }[] | null;
}

/**
 * How many books a series has so far. Hardcover's own number takes in announced ones ("9 books"
 * with eight out), so the numbered places after the last book that's out come off it. A book
 * with no date counts as announced there, but not earlier in the series, where it's only a gap
 * in the catalog. `today` is "2026-12-27".
 */
export function booksOut(series: HardcoverSeries, today: string): number | null {
  const total = series.primary_books_count || series.books_count || null;
  const places = new Map<number, boolean>();
  for (const { position, book } of series.book_series ?? []) {
    if (!book || position == null || position < 1 || !Number.isInteger(position)) continue;
    const out = book.release_date ? book.release_date <= today : book.release_year != null && book.release_year <= Number(today.slice(0, 4));
    places.set(position, out || (places.get(position) ?? false));
  }
  const last = Math.max(0, ...[...places].filter(([, out]) => out).map(([position]) => position));
  if (!total || !last) return total;
  const announced = [...places.keys()].filter((position) => position > last).length;
  // Not below the last one out: Hardcover's number may leave the announced ones out already.
  return Math.min(total, Math.max(last, total - announced));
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

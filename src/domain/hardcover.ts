// Turning a Hardcover library into Book Worms shelf entries. Pure, so it's tested without
// the network; src/lib/hardcover.ts does the fetching.

import { cleanAuthors } from "./authors";

export const HARDCOVER_API = "https://api.hardcover.app/v1/graphql";
export const HARDCOVER_KEYS_URL = "https://hardcover.app/account/api";

/** Hardcover's user_books.status_id. */
export const HARDCOVER_STATUS = {
  1: "want_to_read",
  2: "reading",
  3: "finished",
  4: "reading", // paused
  5: "did_not_finish",
} as const satisfies Record<number, "want_to_read" | "reading" | "finished" | "did_not_finish">;

export interface HardcoverSeriesLink {
  position: number | null;
  featured?: boolean | null;
  series: { id: number; name: string; slug: string | null; books_count: number | null; primary_books_count: number | null } | null;
}

export interface HardcoverUserBook {
  id: number;
  status_id: number;
  rating: number | null;
  first_started_reading_date: string | null;
  last_read_date: string | null;
  edition: { isbn_13: string | null; pages: number | null } | null;
  book: {
    id: number;
    title: string;
    pages: number | null;
    release_year?: number | null;
    image: { url: string | null } | null;
    contributions: { author: { name: string } | null }[] | null;
    book_series: HardcoverSeriesLink[] | null;
  } | null;
}

export interface ImportArgs {
  p_hardcover_id: string;
  p_title: string;
  p_authors: string[];
  p_cover_url: string | null;
  p_page_count: number | null;
  p_isbn13: string | null;
  p_published_year: number | null;
  p_series_id: string | null;
  p_series_name: string | null;
  p_series_slug: string | null;
  p_series_position: number | null;
  p_series_count: number | null;
  p_status: (typeof HARDCOVER_STATUS)[keyof typeof HARDCOVER_STATUS];
  p_rating: number | null;
  p_started_on: string | null;
  p_finished_on: string | null;
  p_user_book_id: string;
}

const date = (value: string | null | undefined) => (value && /^\d{4}-\d{2}-\d{2}/.test(value) ? value.slice(0, 10) : null);

/** The series to show: the one Hardcover features, else the first with a position. */
export function pickSeries(links: readonly HardcoverSeriesLink[] | null | undefined): HardcoverSeriesLink | null {
  const usable = (links ?? []).filter((l) => l.series?.name);
  return usable.find((l) => l.featured) ?? usable.find((l) => l.position != null) ?? usable[0] ?? null;
}

/** Hardcover rates 0.5–5 in halves; Book Worms stores 1–10. */
export function toTenPointRating(rating: number | null | undefined): number | null {
  if (rating == null || !Number.isFinite(rating) || rating <= 0) return null;
  return Math.min(10, Math.max(1, Math.round(rating * 2)));
}

/** One Hardcover shelf entry as arguments for import_hardcover_book, or null to skip it. */
export function toImportArgs(ub: HardcoverUserBook): ImportArgs | null {
  const status = HARDCOVER_STATUS[ub.status_id as keyof typeof HARDCOVER_STATUS];
  const book = ub.book;
  if (!status || !book?.title?.trim()) return null;
  const series = pickSeries(book.book_series);
  const isbn = ub.edition?.isbn_13?.replace(/[^0-9]/g, "") ?? "";
  const cover = book.image?.url ?? null;
  const finished = status === "finished" ? date(ub.last_read_date) : null;
  let started = date(ub.first_started_reading_date);
  if (started && finished && started > finished) started = null;
  return {
    p_hardcover_id: String(book.id),
    p_title: book.title.trim().slice(0, 500),
    p_authors: cleanAuthors((book.contributions ?? []).map((c) => c.author?.name?.trim()).filter((n): n is string => !!n)),
    p_cover_url: cover && cover.startsWith("https://") ? cover : null,
    p_page_count: ub.edition?.pages || book.pages || null,
    p_isbn13: isbn.length === 13 ? isbn : null,
    p_published_year: book.release_year ?? null,
    p_series_id: series?.series ? String(series.series.id) : null,
    p_series_name: series?.series?.name ?? null,
    p_series_slug: series?.series?.slug ?? null,
    p_series_position: series?.position ?? null,
    p_series_count: series?.series?.primary_books_count || series?.series?.books_count || null,
    p_status: status,
    p_rating: toTenPointRating(ub.rating),
    p_started_on: started,
    p_finished_on: finished,
    p_user_book_id: String(ub.id),
  };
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

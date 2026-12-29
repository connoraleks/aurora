/**
 * An author's page as "your place in their books": each series in order with your books ticked
 * off, the book to read next, and the ones that stand alone. Worked out from your own shelf and
 * the author's books from the catalog (/api/v1/authors/books), so your half shows at once and a
 * book you add moves by itself. Mirrored on iPhone in ios/Aurora/Domain/AuthorPage.swift; tests
 * on both sides use the same cases.
 */
import type { AuthorBook } from "./author-catalog";
import { BANNER_MAX, BANNER_MIN } from "./favorite-books";
import { bookKey } from "./search";
import { seriesKey } from "./discovery";
import { seriesOf, type SeriesSource } from "./series-shelf";

export type AuthorShelfEntry = SeriesSource & {
  id: string;
  /** 1 to 10, in half stars. */
  rating: number | null;
  total_pages?: number | null;
  book: SeriesSource["book"] & {
    id: string;
    authors: string[];
    cover_url: string | null;
    page_count?: number | null;
    published_year?: number | null;
  };
};

/** One cover on the page: yours (`status` set), or one from the catalog. */
export interface AuthorTile {
  key: string;
  title: string;
  authors: string[];
  coverUrl: string | null;
  /** Your copy's page; a catalog book gets one when it's opened. */
  bookId: string | null;
  status: string | null;
  rating: number | null;
  year: number | null;
  /** Its number in the series it's shown in. */
  position: number | null;
  /** How many of the author's books are read more than this one (the catalog's order). */
  rank: number;
  /** What the catalog said, for adding the book. */
  candidate: AuthorBook | null;
}

export interface AuthorSeries {
  key: string;
  name: string;
  read: number;
  total: number;
  tiles: AuthorTile[];
}

export interface UpNext {
  tile: AuthorTile;
  series: string;
}

export interface AuthorNumbers {
  read: number;
  pages: number;
  /** Your average in stars, to one decimal; null before you've rated one. */
  average: number | null;
}

export interface AuthorSpace {
  series: AuthorSeries[];
  standalone: AuthorTile[];
  upNext: UpNext | null;
  numbers: AuthorNumbers;
  /** Covers for the band behind the name; empty when there are too few for a row. */
  banner: AuthorTile[];
}

const UNRANKED = 1_000_000;

/** Only what an author's or a series' page draws: a review or a note stays out of the page's data. */
export function forBookSpace(e: AuthorShelfEntry): AuthorShelfEntry {
  const { id, title, subtitle, authors, cover_url, page_count, published_year, series_name, series_position, series_count } = e.book;
  return {
    id: e.id,
    status: e.status,
    updated_at: e.updated_at,
    rating: e.rating,
    total_pages: e.total_pages,
    series_name: e.series_name,
    series_position: e.series_position,
    title_series: e.title_series,
    book: { id, title, subtitle, authors, cover_url, page_count, published_year, series_name, series_position, series_count },
  };
}

/** Books you've finished in each series, by any author: a series can change hands. */
export function readInSeries(shelf: readonly SeriesSource[]): Record<string, number> {
  const out: Record<string, number> = {};
  for (const entry of shelf) {
    const series = entry.status === "finished" ? seriesOf(entry) : null;
    if (series) out[series.key] = (out[series.key] ?? 0) + 1;
  }
  return out;
}

const isSame = (entry: AuthorShelfEntry, book: AuthorBook) => book.bookId === entry.book.id || bookKey(book.title) === bookKey(entry.book.title);

/**
 * `mine` is your books by the author (booksByAuthor), latest touched first, `catalog` theirs,
 * most read first, and `finished` is readInSeries of your whole shelf.
 */
export function authorSpace(mine: readonly AuthorShelfEntry[], catalog: readonly AuthorBook[], finished: Record<string, number>): AuthorSpace {
  const groups = new Map<string, { name: string; confirmed: boolean; count: number; tiles: AuthorTile[] }>();
  const loose: AuthorTile[] = [];
  const place = (tile: AuthorTile, series: { key: string; name: string; confirmed: boolean; count: number | null } | null) => {
    if (!series) return void loose.push(tile);
    const group = groups.get(series.key) ?? { name: series.name, confirmed: series.confirmed, count: 0, tiles: [] };
    // Your books come first, so the name is the one your Library uses.
    if (series.confirmed && !group.confirmed) Object.assign(group, { name: series.name, confirmed: true });
    group.count = Math.max(group.count, series.count ?? 0);
    group.tiles.push(tile);
    groups.set(series.key, group);
  };
  const catalogSeries = (book: AuthorBook | undefined) => {
    const key = book?.seriesName ? seriesKey(book.seriesName) : "";
    return key ? { key, name: book!.seriesName!, position: book!.seriesPosition ?? null, count: null, confirmed: true } : null;
  };

  for (const entry of mine) {
    const at = catalog.findIndex((b) => isSame(entry, b));
    // Your own fix ("not in a series" too) wins; the catalog fills in what your copy doesn't say.
    const series = seriesOf(entry) ?? (entry.series_name == null ? catalogSeries(catalog[at]) : null);
    place(
      {
        key: entry.id,
        title: entry.book.title,
        authors: entry.book.authors,
        coverUrl: entry.book.cover_url,
        bookId: entry.book.id,
        status: entry.status,
        rating: entry.rating,
        // When it first came out, which the catalog knows; your copy may be a later edition.
        year: catalog[at]?.publishedYear ?? entry.book.published_year ?? null,
        position: series?.position ?? null,
        rank: at < 0 ? UNRANKED : at,
        candidate: null,
      },
      series,
    );
  }
  catalog.forEach((book, rank) => {
    if (mine.some((e) => isSame(e, book))) return;
    const series = catalogSeries(book);
    const position = series?.position ?? null;
    // Another edition of a book that's there already: yours, or one more people read.
    if (series && position != null && groups.get(series.key)?.tiles.some((t) => t.position === position)) return;
    place(
      {
        key: book.openLibraryId ?? book.googleBooksId ?? book.isbn13 ?? book.title,
        title: book.title,
        authors: book.authors,
        coverUrl: book.coverUrl,
        bookId: book.bookId ?? null,
        status: book.shelf ?? null,
        rating: null,
        year: book.publishedYear,
        position,
        rank,
        candidate: book,
      },
      series,
    );
  });

  const series: AuthorSeries[] = [];
  for (const [key, group] of groups) {
    // One book of a series isn't a row of its own.
    if (group.tiles.length < 2) {
      loose.push(...group.tiles.map((t) => ({ ...t, position: null })));
      continue;
    }
    const tiles = group.tiles.sort((a, b) => (a.position ?? UNRANKED) - (b.position ?? UNRANKED) || a.rank - b.rank || byTitle(a, b));
    // As the Library counts a series (seriesSummary): what the catalog says, or as many as we know of.
    const highest = Math.floor(Math.max(0, ...tiles.map((t) => t.position ?? 0)));
    const read = Math.max(finished[key] ?? 0, tiles.filter((t) => t.status === "finished").length);
    series.push({ key, name: group.name, read, total: Math.max(group.count, highest, tiles.length, read), tiles });
  }
  // Maps keep the order things were added in: yours by latest touched, then the most read. One you're in the middle of leads.
  const reading = (s: AuthorSeries) => s.tiles.some((t) => t.status === "reading");
  series.sort((a, b) => Number(reading(b)) - Number(reading(a)));

  return {
    series,
    standalone: sortTiles(loose, "read"),
    upNext: nextUp(series),
    numbers: numbersOf(mine),
    banner: bannerOf(mine, series, loose),
  };
}

/**
 * The next book of the first series you've got into and not finished: the first one you haven't
 * read or started. Not from a series you gave up on.
 */
function nextUp(series: readonly AuthorSeries[]): UpNext | null {
  for (const s of series) {
    const started = s.tiles.some((t) => t.status === "finished" || t.status === "reading");
    if (!started || s.tiles.some((t) => t.status === "did_not_finish")) continue;
    const tile = s.tiles.find((t) => t.position != null && (t.status == null || t.status === "want_to_read"));
    if (tile) return { tile, series: s.name };
  }
  return null;
}

function numbersOf(mine: readonly AuthorShelfEntry[]): AuthorNumbers {
  const read = mine.filter((e) => e.status === "finished");
  const ratings = mine.map((e) => e.rating).filter((r): r is number => r != null && r > 0);
  return {
    read: read.length,
    pages: read.reduce((sum, e) => sum + (e.total_pages ?? e.book.page_count ?? 0), 0),
    average: ratings.length ? Math.round((ratings.reduce((a, r) => a + r, 0) / ratings.length / 2) * 10) / 10 : null,
  };
}

/** Your covers first, then the most read. */
function bannerOf(mine: readonly AuthorShelfEntry[], series: readonly AuthorSeries[], loose: readonly AuthorTile[]): AuthorTile[] {
  const order = new Map(mine.map((e, i) => [e.id, i - mine.length]));
  const tiles = [...series.flatMap((s) => s.tiles), ...loose]
    .filter((t) => t.coverUrl)
    .sort((a, b) => (order.get(a.key) ?? a.rank) - (order.get(b.key) ?? b.rank))
    .slice(0, BANNER_MAX);
  return tiles.length < BANNER_MIN ? [] : tiles;
}

export const AUTHOR_SORTS = [
  { key: "read", label: "Most read" },
  { key: "new", label: "Newest" },
  { key: "title", label: "Title" },
] as const;
export type AuthorSort = (typeof AUTHOR_SORTS)[number]["key"];

const plain = (title: string) => title.toLowerCase().replace(/^(the|a|an)\s+/, "");
const byTitle = (a: AuthorTile, b: AuthorTile) => (plain(a.title) < plain(b.title) ? -1 : plain(a.title) > plain(b.title) ? 1 : 0);

/** The standalone books in the order picked. A book without a cover or a year comes after those with one. */
export function sortTiles(tiles: readonly AuthorTile[], sort: AuthorSort): AuthorTile[] {
  const mostRead = (a: AuthorTile, b: AuthorTile) => Number(!a.coverUrl) - Number(!b.coverUrl) || a.rank - b.rank || byTitle(a, b);
  return [...tiles].sort((a, b) => {
    if (sort === "title") return byTitle(a, b);
    if (sort === "new") return (b.year ?? 0) - (a.year ?? 0) || mostRead(a, b);
    return mostRead(a, b);
  });
}

/** The cover a long series opens on: the one before the first you haven't read, so your place is in view. */
export function placeInSeries(series: AuthorSeries): number {
  const at = series.tiles.findIndex((t) => t.status !== "finished");
  return series.read > 0 ? Math.max(0, (at < 0 ? series.tiles.length : at) - 1) : 0;
}

/** A place in a series as it's written: 2, 2.5. */
export const seriesNumber = (n: number) => String(Math.round(n * 100) / 100);

/** Under a cover in a series: "3", "4 · Reading", or nothing for one without a number. */
export function seriesTileLabel(tile: AuthorTile): string {
  return [tile.position != null && seriesNumber(tile.position), tile.status === "reading" && "Reading"].filter(Boolean).join(" · ");
}

/** "The Dark Tower, book 5" */
export function upNextLine(next: UpNext): string {
  return next.tile.position != null ? `${next.series}, book ${seriesNumber(next.tile.position)}` : next.series;
}

/** What a screen reader says for a cover: "The Waste Lands, book 3, Read". */
export function tileSpoken(tile: AuthorTile, statusLabels: Readonly<Record<string, string>>): string {
  return [tile.title, tile.position != null && `book ${seriesNumber(tile.position)}`, tile.status ? (statusLabels[tile.status] ?? null) : "Not in your library"]
    .filter(Boolean)
    .join(", ");
}

/** "Born 1947" for someone living, "1835–1910" otherwise. */
export function authorLife(years: string | null | undefined): string | null {
  if (!years) return null;
  const born = /^(\d{4})\s*–\s*$/.exec(years.trim());
  return born ? `Born ${born[1]}` : years;
}

/**
 * Series in Search and on a series' page: the books of a series gathered from what the catalogs
 * and your own library say about each book, because no catalog we may use lists series by
 * themselves. The iPhone app mirrors what it needs in ios/Aurora/Domain/SeriesSearch.swift.
 */
import type { AuthorBook } from "./author-catalog";
import { authorSpace, seriesNumber, type AuthorShelfEntry, type AuthorTile } from "./author-page";
import { authorKey } from "./author-search";
import { hardcoverDocuments } from "./book-search";
import { seriesKey } from "./discovery";
import { bookKey, matchScore } from "./search";
import { seriesOf } from "./series-shelf";
import { counted } from "./words";

/** A series as Search lists it. */
export interface SeriesResult {
  /** seriesKey(name). */
  key: string;
  name: string;
  author: string | null;
  /** How many books it has, as far as anyone knows. */
  count: number;
  /** Its first few books in reading order, for the stack of covers. */
  books: Pick<AuthorBook, "title" | "authors" | "coverUrl">[];
}

/** One of those with how many of its books are in your library. */
export interface SeriesMatch extends SeriesResult {
  libraryCount: number;
}

/** The covers in a series' stack. */
export const SERIES_COVERS = 3;

export interface SeriesGroup {
  key: string;
  name: string;
  author: string | null;
  /** In reading order. */
  books: AuthorBook[];
}

/**
 * Books that say their series, gathered into series, the most read first (`books` come most read
 * first). A name two authors use is one series each only when they take the same number: a series
 * can change hands ("The Wheel of Time"), but it has one book 1. One place holds one book, the
 * most read; a book without a number stays after the numbered ones.
 */
export function gatherSeries(books: readonly AuthorBook[]): SeriesGroup[] {
  const groups: SeriesGroup[] = [];
  for (const book of books) {
    const name = book.seriesName?.trim();
    const key = name ? seriesKey(name) : "";
    if (!name || !key) continue;
    const by = authorKey(book.authors[0] ?? "");
    const same = groups.filter((g) => g.key === key);
    const theirs = same.find((g) => !by || !g.author || authorKey(g.author) === by);
    const at = (g: SeriesGroup) => book.seriesPosition != null && g.books.some((b) => b.seriesPosition === book.seriesPosition);
    const group = theirs ?? same.find((g) => !at(g));
    if (!group) {
      groups.push({ key, name, author: book.authors[0] ?? null, books: [book] });
      continue;
    }
    group.author ??= book.authors[0] ?? null;
    if (at(group) || group.books.some((b) => bookKey(b.title) === bookKey(book.title))) continue;
    group.books.push(book);
  }
  const place = (b: AuthorBook) => b.seriesPosition ?? Number.MAX_SAFE_INTEGER;
  for (const g of groups) g.books = g.books.map((b, i) => ({ b, i })).sort((a, z) => place(a.b) - place(z.b) || a.i - z.i).map((x) => x.b);
  return groups;
}

/** How many books a series has going by the books we know of it: their number, or the highest place among them. */
export function booksKnown(books: readonly Pick<AuthorBook, "seriesPosition">[]): number {
  return Math.max(books.length, Math.floor(Math.max(0, ...books.map((b) => b.seriesPosition ?? 0))));
}

/**
 * Series that fit what was typed, best fit first, in the order given (most read first) when they
 * fit as well. A "series" of one book is left out: it's a book.
 */
export function rankSeries<T extends SeriesResult>(query: string, series: readonly T[], limit = 8): T[] {
  return series
    .map((s, i) => ({ s, i, fit: matchScore(query, s.name, [s.author]) }))
    .filter((x) => x.fit > 0 && x.s.count > 1)
    .sort((a, b) => Number(b.fit === 4) - Number(a.fit === 4) || Number(b.fit >= 2) - Number(a.fit >= 2) || a.i - b.i)
    .slice(0, limit)
    .map((x) => x.s);
}

/** Lists of the same series from several catalogs as one: the first to name it wins, the rest fill in what it doesn't say. */
export function joinSeries(...lists: readonly (readonly SeriesResult[])[]): SeriesResult[] {
  const out: SeriesResult[] = [];
  for (const s of lists.flat()) {
    const known = out.find((o) => o.key === s.key && (!o.author || !s.author || authorKey(o.author) === authorKey(s.author)));
    if (!known) {
      out.push({ ...s });
      continue;
    }
    known.author ??= s.author;
    known.count = Math.max(known.count, s.count);
    if (known.books.filter((b) => b.coverUrl).length < s.books.filter((b) => b.coverUrl).length) known.books = s.books;
  }
  return out;
}

/** The series among your own books that fit what you typed, best fit first, then the latest touched. */
export function librarySeries(query: string, shelf: readonly AuthorShelfEntry[], limit = 12): SeriesMatch[] {
  const found = new Map<string, { name: string; count: number; entries: { entry: AuthorShelfEntry; position: number | null }[] }>();
  for (const entry of shelf) {
    const series = seriesOf(entry);
    if (!series) continue;
    const s = found.get(series.key) ?? { name: series.name, count: 0, entries: [] };
    s.count = Math.max(s.count, series.count ?? 0, Math.floor(series.position ?? 0));
    s.entries.push({ entry, position: series.position });
    found.set(series.key, s);
  }
  const all = [...found].map(([key, s]): SeriesMatch => {
    const inOrder = s.entries.sort((a, b) => (a.position ?? Number.MAX_SAFE_INTEGER) - (b.position ?? Number.MAX_SAFE_INTEGER));
    return {
      key,
      name: s.name,
      author: inOrder[0].entry.book.authors[0] ?? null,
      count: Math.max(s.count, s.entries.length),
      books: inOrder.slice(0, SERIES_COVERS).map(({ entry }) => ({ title: entry.book.title, authors: entry.book.authors, coverUrl: entry.book.cover_url })),
      libraryCount: s.entries.length,
    };
  });
  return rankSeries(query, all, limit);
}

/** Yours first, then the catalog's that aren't already there. The catalog fills in how many books yours has, and covers for its stack. */
export function mergeSeries(mine: readonly SeriesMatch[], catalog: readonly SeriesResult[], limit: number): SeriesMatch[] {
  const left = [...catalog];
  const yours = mine.map((s) => {
    const at = left.findIndex((c) => c.key === s.key && (!c.author || !s.author || authorKey(c.author) === authorKey(s.author)));
    const known = at < 0 ? null : left.splice(at, 1)[0];
    if (!known) return s;
    return { ...s, count: Math.max(s.count, known.count), books: known.books.length > s.books.length ? known.books : s.books };
  });
  return [...yours, ...left.map((s) => ({ ...s, libraryCount: 0 }))].slice(0, limit);
}

/** Hardcover's series search, the most read first. Its books come as titles, so their covers are drawn ones. */
export function parseHardcoverSeries(results: unknown): SeriesResult[] {
  const text = (v: unknown) => (typeof v === "string" ? v.replace(/\s+/g, " ").trim().slice(0, 300) : "");
  const size = (v: unknown) => (typeof v === "number" && v > 0 ? Math.floor(v) : 0);
  return hardcoverDocuments(results)
    .map((d) => ({ d, name: text(d.name), readers: size(d.readers_count) }))
    .filter((s) => seriesKey(s.name))
    .sort((a, b) => b.readers - a.readers)
    .map(({ d, name }) => {
      const author = text(d.author_name) || text((d.author as { name?: unknown } | null)?.name) || null;
      const titles = (Array.isArray(d.books) ? d.books : []).map((b) => text(typeof b === "string" ? b : (b as { title?: unknown } | null)?.title)).filter(Boolean);
      return {
        key: seriesKey(name),
        name,
        author,
        count: size(d.primary_books_count) || size(d.books_count),
        books: titles.slice(0, SERIES_COVERS).map((title) => ({ title, authors: author ? [author] : [], coverUrl: null })),
      };
    });
}

/** "Frank Herbert · 6 books · 1 in your library" */
export function seriesLine(s: Pick<SeriesMatch, "author" | "count" | "libraryCount">): string {
  return [s.author, counted(s.count, "book"), s.libraryCount > 0 && `${s.libraryCount} in your library`].filter(Boolean).join(" · ");
}

/** The series' page. Its author rides along, for a name two authors use. */
export function seriesHref(name: string, author?: string | null): string {
  const path = `/series/${encodeURIComponent(name.trim())}`;
  return author?.trim() ? `${path}?author=${encodeURIComponent(author.trim())}` : path;
}

/** A series' page: its books in reading order, yours marked. */
export interface SeriesSpace {
  tiles: AuthorTile[];
  /** How many of them are in your library. */
  mine: number;
  read: number;
  /** The ones you could add, in order. */
  missing: AuthorTile[];
}

/**
 * The page's books from your shelf and the catalog's (`found`, most read first). Your copy counts
 * when your library files it in this series, or when it's one of the series' books by title.
 */
export function seriesSpace(name: string, author: string | null, shelf: readonly AuthorShelfEntry[], found: readonly AuthorBook[]): SeriesSpace {
  const key = seriesKey(name);
  const by = author ? authorKey(author) : null;
  const theirs = (authors: readonly string[]) => !by || authors.some((a) => authorKey(a) === by);
  const mine = shelf.flatMap((entry) => {
    const series = seriesOf(entry);
    const listed = found.find((b) => b.bookId === entry.book.id || (bookKey(b.title) === bookKey(entry.book.title) && authorKey(b.authors[0] ?? "") === authorKey(entry.book.authors[0] ?? "")));
    const position = series?.key === key ? series.position : null;
    // Another author's copy stays when its place is free: a series can change hands.
    const inIt = series?.key === key && (theirs(entry.book.authors) || position == null || !found.some((b) => b.seriesPosition === position));
    // "Not in a series" is your own word on it.
    if (entry.series_name === "" || !(listed || inIt)) return [];
    return [{ ...entry, title_series: null, series_name: name, series_position: position ?? listed?.seriesPosition ?? null }];
  });
  const space = authorSpace(
    mine,
    found.map((b) => ({ ...b, seriesName: name })),
    {},
  );
  const tiles = [...space.series.flatMap((s) => s.tiles), ...space.standalone];
  return {
    tiles,
    mine: tiles.filter((t) => t.status != null).length,
    read: tiles.filter((t) => t.status === "finished").length,
    missing: tiles.filter((t) => t.status == null && t.candidate),
  };
}

/** "6 books · 2 in your library", under the series' name on its page. */
export function seriesCountLine(space: Pick<SeriesSpace, "tiles" | "mine">): string {
  return [counted(space.tiles.length, "book"), space.mine > 0 && `${space.mine} in your library`].filter(Boolean).join(" · ");
}

/** "2. Dune Messiah": a book on its series' page. One without a number is just its title. */
export function numberedTitle(tile: Pick<AuthorTile, "title" | "position">): string {
  return tile.position == null ? tile.title : `${seriesNumber(tile.position)}. ${tile.title}`;
}

/** Your books that can be on the page: the ones filed in this series, and the rest by its author, which may be in it without saying. */
export function shelfForSeries<T extends AuthorShelfEntry>(name: string, author: string | null, shelf: readonly T[]): T[] {
  const key = seriesKey(name);
  const by = author ? authorKey(author) : null;
  return shelf.filter((e) => seriesOf(e)?.key === key || (by !== null && e.book.authors.some((a) => authorKey(a) === by)));
}

/** "Add the other 4 books", or null when there's none to add. */
export function addRestLabel(space: Pick<SeriesSpace, "mine" | "missing">): string | null {
  const n = space.missing.length;
  if (n === 0) return null;
  if (space.mine === 0) return n === 1 ? "Add the book" : `Add all ${n} books`;
  return n === 1 ? "Add the other book" : `Add the other ${n} books`;
}

/** More than this at once, and the page asks first. */
export const ADD_REST_ASKS = 10;
/** The most one press adds. */
export const ADD_REST_MOST = 60;

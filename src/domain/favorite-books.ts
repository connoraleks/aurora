/**
 * The books behind a profile's favorites: a stack of covers for each favorite author and
 * series, how many of them there are, and the band of covers behind the reader's name (the
 * banner). Worked out from the shelf the viewer may already see, so nothing here shows a book
 * the bookcase below wouldn't; where the shelf isn't shared, favorites are names and the banner
 * is the Top 8 the database sends for that viewer.
 * Mirrored on iPhone in ios/Aurora/Domain/FavoriteBooks.swift; tests on both sides use the same cases.
 */

import { authorKey } from "./author-search";
import { seriesKey } from "./discovery";
import type { Favorites } from "./profile-showcase";
import type { SpaceBook } from "./profile-space";
import { seriesShelves, type SeriesSource } from "./series-shelf";

/** How many covers a favorite's stack shows. */
export const FAVORITE_STACK = 4;
/** The most covers the banner holds, and the fewest it takes: with less than a row, the header stays plain. */
export const BANNER_MAX = 14;
export const BANNER_MIN = 5;

export type ShelvedBook = SeriesSource & {
  id: string;
  /** 1 to 10, in half stars. */
  rating: number | null;
  book: SeriesSource["book"] & { id: string; authors: string[]; cover_url: string | null };
};

export interface FavoriteStack {
  /** The favorite as its owner wrote it. */
  name: string;
  books: SpaceBook[];
  /** An author's "12 read", or how many are on the shelf when none is read yet; a series' "4 in library". */
  detail: string;
}

export interface FavoriteSeriesStack extends FavoriteStack {
  /** Its key in the bookcase, which can be of another name for the same series. */
  key: string;
}

export interface FavoriteStacks {
  authors: FavoriteStack[];
  series: FavoriteSeriesStack[];
  /** Favorites with no book on the shelf: shown by name. */
  otherAuthors: string[];
  otherSeries: string[];
}

const spaceBook = ({ book }: ShelvedBook): SpaceBook => ({ id: book.id, title: book.title, authors: book.authors, cover_url: book.cover_url });

const STATUS_RANK: Record<string, number> = { finished: 0, reading: 1, want_to_read: 2 };

/** Best first: a book with a cover, then read before not, the higher rating, the latest touched, and the title. */
function byShowing(a: ShelvedBook, b: ShelvedBook): number {
  return (
    Number(!a.book.cover_url) - Number(!b.book.cover_url) ||
    (STATUS_RANK[a.status] ?? 3) - (STATUS_RANK[b.status] ?? 3) ||
    (b.rating ?? 0) - (a.rating ?? 0) ||
    (a.updated_at < b.updated_at ? 1 : a.updated_at > b.updated_at ? -1 : 0) ||
    (a.book.title < b.book.title ? -1 : a.book.title > b.book.title ? 1 : 0)
  );
}

function byAuthor(shelf: readonly ShelvedBook[], name: string): ShelvedBook[] {
  const key = authorKey(name);
  return key ? shelf.filter((e) => e.book.authors.some((a) => authorKey(a) === key)).sort(byShowing) : [];
}

const read = (entries: readonly ShelvedBook[]) => entries.filter((e) => e.status === "finished").length;

/** A favorite series' books in reading order, whichever of the catalog's names for it was picked. */
function inSeries(shelf: readonly ShelvedBook[], name: string): { key: string; entries: ShelvedBook[] } | null {
  const key = seriesKey(name);
  return (key && seriesShelves(shelf).series.find((s) => s.keys.includes(key))) || null;
}

export function favoriteStacks(favorites: Favorites, shelf: readonly ShelvedBook[]): FavoriteStacks {
  const out: FavoriteStacks = { authors: [], series: [], otherAuthors: [], otherSeries: [] };
  for (const name of favorites.authors) {
    const entries = byAuthor(shelf, name);
    if (entries.length === 0) out.otherAuthors.push(name);
    else {
      const done = read(entries);
      const detail = done > 0 ? `${done} read` : `${entries.length} ${entries.length === 1 ? "book" : "books"}`;
      out.authors.push({ name, books: entries.slice(0, FAVORITE_STACK).map(spaceBook), detail });
    }
  }
  for (const name of favorites.series) {
    const found = inSeries(shelf, name);
    if (!found) out.otherSeries.push(name);
    else out.series.push({ name, key: found.key, books: found.entries.slice(0, FAVORITE_STACK).map(spaceBook), detail: `${found.entries.length} in library` });
  }
  return out;
}

/**
 * The covers behind the name: the Top 8 in its order, then the favorite authors and series
 * taking turns, then the reader's best-rated finished books. Only books with a cover, none
 * twice. Empty when there are too few to fill a row.
 */
export function bannerBooks(topBooks: readonly SpaceBook[], favorites: Favorites, shelf: readonly ShelvedBook[]): SpaceBook[] {
  const picked = new Map<string, SpaceBook>();
  const add = (book: SpaceBook | undefined) => {
    if (book?.cover_url && picked.size < BANNER_MAX && !picked.has(book.id)) picked.set(book.id, book);
  };
  topBooks.forEach(add);
  const groups = [...favorites.authors.map((name) => byAuthor(shelf, name)), ...favorites.series.map((name) => inSeries(shelf, name)?.entries ?? [])];
  const longest = Math.max(0, ...groups.map((g) => g.length));
  for (let i = 0; i < longest; i++) for (const group of groups) add(group[i] && spaceBook(group[i]));
  shelf
    .filter((e) => e.status === "finished")
    .sort(byShowing)
    .forEach((e) => add(spaceBook(e)));
  return picked.size < BANNER_MIN ? [] : [...picked.values()];
}

/** What a number of the header opens: the books it counts, or the trophies. */
export type HeaderNumberOpens = "books" | "year" | "reading" | "trophies";

export interface HeaderNumber {
  value: number;
  label: string;
  /** Null when there is no such list to open. */
  opens: HeaderNumberOpens | null;
}

/**
 * The numbers under the name: books read, read this year, being read now, and trophies earned.
 * `summary` is reader_summary()'s, null for someone who may not see the reading. A zero is left
 * out. `datesShown` is false for a reader who keeps from others when they read each book: this
 * year's books can't be listed then. Trophies count also when their Achievements card is hidden:
 * that tidies the page, and who may see them is the library's privacy setting.
 */
export function headerNumbers(
  summary: { books_all_time: number; books_this_year: number } | null,
  shelf: readonly { status: string }[],
  trophies: number,
  datesShown = true,
): HeaderNumber[] {
  if (!summary) return [];
  const numbers: HeaderNumber[] = [
    { value: summary.books_all_time, label: summary.books_all_time === 1 ? "book read" : "books read", opens: "books" },
    { value: summary.books_this_year, label: "this year", opens: datesShown ? "year" : null },
    { value: shelf.filter((e) => e.status === "reading").length, label: "reading now", opens: "reading" },
    { value: trophies, label: trophies === 1 ? "trophy" : "trophies", opens: "trophies" },
  ];
  return numbers.filter((n) => n.value > 0);
}

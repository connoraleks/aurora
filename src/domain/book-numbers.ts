/**
 * Your books in numbers: what a reader finished, counted by rating, genre, author, decade
 * and length, for one year or for all time. Nothing here is stored or typed in: it is added
 * up from the copies already in a library, on the server, for both apps. The website draws
 * the answer; the iPhone app gets the same answer from /api/v1/numbers and draws it, so the
 * rules live here once.
 *
 * Every count carries the books behind it (`ids`), so a tap on a bar opens exactly the books
 * that made it, with no second set of rules to keep in step.
 */

import { nameKey } from "./authors";
import { titleOrderKey } from "./bookcase";
import { genre as genreInfo, genreOf, genreRank } from "./genres";
import type { ReadingFormat } from "./progress";
import { averageStars, formatStars } from "./reviews";
import { LABELS } from "./settings";
import { counted, formatCount } from "./words";

/** One finished copy, as the numbers see it. Single comic issues never get here. */
export interface NumbersBook {
  /** The book's id: its page is /books/<id>. */
  id: string;
  title: string;
  authors: string[];
  /** The cover its reader shows. */
  coverUrl: string | null;
  /** The genre the Library sorts it under (genreOf). */
  genre: string | null;
  /** The year the book first came out, where the catalog knows it. */
  publishedYear: number | null;
  pages: number | null;
  /** The audiobook's length, for a copy listened to. */
  seconds: number | null;
  format: ReadingFormat | null;
  /** 1 to 10 (half stars), or null when not rated. */
  rating: number | null;
  /** YYYY-MM-DD, or null: no day was given, or its reader keeps their dates to themselves. */
  finishedOn: string | null;
}

/** A copy on somebody's shelf with its book, as a library or a profile loads it. */
export interface NumbersCopy {
  status: string;
  format: ReadingFormat | null;
  total_pages: number | null;
  total_seconds: number | null;
  rating: number | string | null;
  finished_on: string | null;
  /** The genre its reader filed it under, if they did. */
  genre?: string | null;
  book: {
    id: string;
    title: string;
    authors?: readonly string[] | null;
    published_year?: number | null;
    page_count?: number | null;
    cover_url?: string | null;
    comic_kind?: string | null;
    subjects?: readonly string[] | null;
  };
}

/** The finished books among a shelf's copies. Single comic issues stay out, as they do for the yearly goal. */
export function finishedBooks(shelf: readonly NumbersCopy[]): NumbersBook[] {
  return shelf
    .filter((copy) => copy.status === "finished" && copy.book && copy.book.comic_kind !== "issue")
    .map((copy) => ({
      id: copy.book.id,
      title: copy.book.title,
      authors: [...(copy.book.authors ?? [])],
      coverUrl: copy.book.cover_url ?? null,
      genre: genreOf({ genre: copy.genre, book: copy.book }),
      publishedYear: copy.book.published_year ?? null,
      pages: copy.total_pages ?? copy.book.page_count ?? null,
      seconds: copy.total_seconds,
      format: copy.format,
      rating: copy.rating == null ? null : Number(copy.rating),
      finishedOn: copy.finished_on,
    }));
}

export type NumbersScope = { kind: "all" } | { kind: "year"; year: number };

/** A highest-rated list only names something with this many rated books behind it. */
export const MIN_RATED = { genre: 3, decade: 3, author: 2 } as const;

/** How many authors a list names at most; the count of all of them is given beside it. */
export const MAX_AUTHORS = 20;

/** One number and the books behind it. */
export interface NumbersGroup {
  /** What it is within its chart: a genre's slug, an author's name key, "2010", "under-200". */
  key: string;
  label: string;
  books: number;
  /** How many of them are rated, and their average in stars (one decimal). */
  rated: number;
  average: number | null;
  /** 0 to 1: its size against the biggest of its chart, for a bar. */
  bar: number;
  /** The books behind it, best rated first. */
  ids: string[];
  /** The page of those books is called this: "Fantasy in 2026". */
  heading: string;
  /** And says this under it: "12 books · average 4.1 stars". */
  line: string;
}

export interface NumbersFact {
  id: string;
  title: string;
  /** "1818", "782 pages". */
  detail: string;
}

export interface BookNumbers {
  scope: NumbersScope;
  /** Years with a finished book, newest first. Empty when the dates are kept private. */
  years: number[];
  /** Every finished book in the scope. */
  all: NumbersGroup;
  /** Pages of the copies read on paper or as ebooks, and seconds of the ones listened to. */
  pages: number;
  seconds: number;
  ratings: {
    /** Ten bars, half a star to five. */
    bars: NumbersGroup[];
    rated: number;
    /** The rating given most often (the higher one in a tie). */
    most: NumbersGroup | null;
    five: NumbersGroup;
    unrated: NumbersGroup;
  };
  genres: { most: NumbersGroup[]; best: NumbersGroup[]; none: NumbersGroup | null };
  authors: {
    most: NumbersGroup[];
    best: NumbersGroup[];
    /** How many different authors, also beyond the list. */
    count: number;
    /** A year only: authors with nothing finished before it. `books` counts the authors. */
    fresh: NumbersGroup | null;
  };
  decades: { bars: NumbersGroup[]; best: NumbersGroup | null; oldest: NumbersFact | null; newest: NumbersFact | null };
  length: { bars: NumbersGroup[]; averagePages: number | null; longest: NumbersFact | null; formats: NumbersGroup[] };
  /** Every book a group names, by id. */
  library: Record<string, NumbersBook>;
}

export const scopeParam = (scope: NumbersScope): string => (scope.kind === "all" ? "all" : String(scope.year));

/** "2026" or "All time", for the switch. */
export const scopeLabel = (scope: NumbersScope): string => (scope.kind === "all" ? "All time" : String(scope.year));

/** Years with a finished book, newest first. */
export function finishedYears(books: readonly NumbersBook[]): number[] {
  const years = new Set<number>();
  for (const b of books) if (b.finishedOn) years.add(Number(b.finishedOn.slice(0, 4)));
  return [...years].filter((y) => Number.isInteger(y) && y > 0).sort((a, b) => b - a);
}

/**
 * The scope a page opens on. What was asked for when it makes sense ("all", or a year with a
 * finished book); otherwise this year if something was finished in it, else all time.
 */
export function pickScope(
  asked: string | null | undefined,
  books: readonly NumbersBook[],
  thisYear: number,
): NumbersScope {
  const years = finishedYears(books);
  if (asked === "all" || years.length === 0) return { kind: "all" };
  const year = Number(asked);
  if (asked && years.includes(year)) return { kind: "year", year };
  return years.includes(thisYear) ? { kind: "year", year: thisYear } : { kind: "all" };
}

const inScope = (b: NumbersBook, scope: NumbersScope): boolean =>
  scope.kind === "all" || (!!b.finishedOn && Number(b.finishedOn.slice(0, 4)) === scope.year);

/** By title the way the Library orders them: "The Hobbit" under H. */
const byTitle = (a: NumbersBook, b: NumbersBook): number => titleOrderKey(a.title).localeCompare(titleOrderKey(b.title));

/** Best rated first, then the latest finish, then by title: the order of every list of books. */
function byRating(a: NumbersBook, b: NumbersBook): number {
  return (
    (b.rating ?? 0) - (a.rating ?? 0) ||
    (b.finishedOn ?? "").localeCompare(a.finishedOn ?? "") ||
    byTitle(a, b)
  );
}

export const BOOK_ORDERS = [
  { key: "rating", label: "Highest rated" },
  { key: "finished", label: "Latest finish" },
  { key: "title", label: "Title" },
] as const;
export type BookOrder = (typeof BOOK_ORDERS)[number]["key"];
export const isBookOrder = (v: unknown): v is BookOrder => BOOK_ORDERS.some((o) => o.key === v);

/** The books behind a number, in the order asked for. */
export function orderedBooks(books: readonly NumbersBook[], order: BookOrder): NumbersBook[] {
  const list = [...books];
  if (order === "title") return list.sort(byTitle);
  if (order === "finished")
    return list.sort((a, b) => (b.finishedOn ?? "").localeCompare(a.finishedOn ?? "") || byRating(a, b));
  return list.sort(byRating);
}

/**
 * Every book of an answer by id, in each order a list can take besides best rated (a group's
 * own `ids`). The iPhone app sorts a list by its place here, so no ordering rule is written twice.
 */
export function bookOrders(numbers: BookNumbers): Record<Exclude<BookOrder, "rating">, string[]> {
  const books = Object.values(numbers.library);
  return {
    finished: orderedBooks(books, "finished").map((b) => b.id),
    title: orderedBooks(books, "title").map((b) => b.id),
  };
}

const LENGTHS = [
  { key: "under-200", label: "Under 200 pages", from: 0, to: 199 },
  { key: "200-399", label: "200 to 399", from: 200, to: 399 },
  { key: "400-599", label: "400 to 599", from: 400, to: 599 },
  { key: "600-up", label: "600 and over", from: 600, to: Infinity },
] as const;

/** How many decades the chart shows before the rest become one "Earlier" bar. */
const DECADE_BARS = 7;

/** Everything the page shows, for the books a reader finished. */
export function bookNumbers(finished: readonly NumbersBook[], scope: NumbersScope): BookNumbers {
  const books = finished.filter((b) => inScope(b, scope));
  const when = scope.kind === "all" ? ", all time" : ` in ${scope.year}`;

  const group = (key: string, label: string, list: readonly NumbersBook[], phrase = label): NumbersGroup => {
    const sorted = [...list].sort(byRating);
    const rated = sorted.filter((b) => b.rating != null);
    const average = averageStars(rated.map((b) => b.rating));
    return {
      key,
      label,
      books: sorted.length,
      rated: rated.length,
      average,
      bar: 0,
      ids: sorted.map((b) => b.id),
      heading: `${phrase}${when}`,
      line: [counted(sorted.length, "book"), average != null ? `average ${average.toFixed(1)} stars` : null]
        .filter(Boolean)
        .join(" · "),
    };
  };
  /** Bars against the biggest of the chart. */
  const sized = (groups: NumbersGroup[]): NumbersGroup[] => {
    const most = Math.max(1, ...groups.map((g) => g.books));
    return groups.map((g) => ({ ...g, bar: g.books / most }));
  };
  const mostRead = (a: NumbersGroup, b: NumbersGroup) =>
    b.books - a.books || (b.average ?? 0) - (a.average ?? 0) || a.label.localeCompare(b.label);
  const bestRated = (min: number) => (groups: readonly NumbersGroup[]) =>
    sized(groups.filter((g) => g.rated >= min).sort((a, b) => (b.average ?? 0) - (a.average ?? 0) || mostRead(a, b)));

  // Ratings.
  const ratingBars = sized(
    Array.from({ length: 10 }, (_, i) => {
      const rating = i + 1;
      return group(
        String(rating),
        formatStars(rating),
        books.filter((b) => b.rating === rating),
        `Rated ${formatStars(rating)}`,
      );
    }),
  );
  const ratedCount = ratingBars.reduce((n, g) => n + g.books, 0);
  const most = ratedCount > 0 ? ratingBars.reduce((top, g) => (g.books >= top.books ? g : top)) : null;

  // Genres.
  const byGenre = new Map<string, NumbersBook[]>();
  const noGenre: NumbersBook[] = [];
  for (const b of books) {
    if (b.genre && genreInfo(b.genre)) byGenre.set(b.genre, [...(byGenre.get(b.genre) ?? []), b]);
    else noGenre.push(b);
  }
  const genreGroups = [...byGenre.entries()]
    .map(([slug, list]) => group(slug, genreInfo(slug)!.label, list))
    .sort((a, b) => mostRead(a, b) || genreRank(a.key) - genreRank(b.key));

  // Authors: a book by two people counts for each.
  const byAuthor = new Map<string, { name: string; list: NumbersBook[] }>();
  for (const b of books) {
    const seen = new Set<string>();
    for (const name of b.authors) {
      const key = nameKey(name);
      if (!key || seen.has(key)) continue;
      seen.add(key);
      const entry = byAuthor.get(key) ?? { name, list: [] };
      entry.list.push(b);
      byAuthor.set(key, entry);
    }
  }
  const authorGroups = [...byAuthor.entries()].map(([key, a]) => group(key, a.name, a.list)).sort(mostRead);
  let fresh: NumbersGroup | null = null;
  if (scope.kind === "year") {
    const start = `${scope.year}-01-01`;
    // A finished book with no day counts as read before: better to miss a new author than to call an old favorite new.
    const before = new Set(
      finished.filter((b) => !b.finishedOn || b.finishedOn < start).flatMap((b) => b.authors.map(nameKey)),
    );
    const newKeys = [...byAuthor.keys()].filter((key) => !before.has(key));
    const theirs = new Set(newKeys.flatMap((key) => byAuthor.get(key)!.list));
    fresh = { ...group("new", "New to you this year", [...theirs], "Authors new to you"), books: newKeys.length };
  }

  // Decades, by when the book first came out.
  const dated = books.filter((b) => b.publishedYear != null && b.publishedYear > 0);
  const byDecade = new Map<number, NumbersBook[]>();
  for (const b of dated) {
    const decade = Math.floor(b.publishedYear! / 10) * 10;
    byDecade.set(decade, [...(byDecade.get(decade) ?? []), b]);
  }
  const decadesFound = [...byDecade.keys()].sort((a, b) => a - b);
  const decadeLabel = (d: number) => `${d}s`;
  let decadeGroups: NumbersGroup[] = [];
  if (decadesFound.length > 0) {
    const last = decadesFound[decadesFound.length - 1];
    const first = Math.max(decadesFound[0], last - (DECADE_BARS - 1) * 10);
    const earlier = dated.filter((b) => b.publishedYear! < first);
    if (earlier.length > 0) decadeGroups.push(group("earlier", "Earlier", earlier, `Books from before ${first}`));
    for (let d = first; d <= last; d += 10)
      decadeGroups.push(group(String(d), decadeLabel(d), byDecade.get(d) ?? [], `Books from the ${decadeLabel(d)}`));
    decadeGroups = sized(decadeGroups);
  }
  const byYear = [...dated].sort((a, b) => a.publishedYear! - b.publishedYear! || byTitle(a, b));
  const yearFact = (b: NumbersBook | undefined): NumbersFact | null =>
    b ? { id: b.id, title: b.title, detail: String(b.publishedYear) } : null;

  // Length.
  const paged = books.filter((b) => b.pages != null && b.pages > 0);
  const longest = paged.reduce<NumbersBook | null>((top, b) => (!top || b.pages! > top.pages! ? b : top), null);
  const formats = (["physical", "ebook", "audiobook"] as const)
    .map((f) =>
      group(
        f,
        LABELS.format[f],
        books.filter((b) => b.format === f),
        `Read as ${LABELS.format[f].toLowerCase()}`,
      ),
    )
    .filter((g) => g.books > 0);

  const named = new Set<string>(books.map((b) => b.id));
  return {
    scope,
    years: finishedYears(finished),
    all: group("all", "Books finished", books),
    pages: books.reduce((n, b) => n + (b.format === "audiobook" ? 0 : (b.pages ?? 0)), 0),
    seconds: books.reduce((n, b) => n + (b.format === "audiobook" ? (b.seconds ?? 0) : 0), 0),
    ratings: {
      bars: ratingBars,
      rated: ratedCount,
      most,
      five: ratingBars[9],
      unrated: group(
        "unrated",
        "Not rated yet",
        books.filter((b) => b.rating == null),
      ),
    },
    genres: {
      most: sized(genreGroups),
      best: bestRated(MIN_RATED.genre)(genreGroups),
      none: noGenre.length > 0 ? group("none", "No genre yet", noGenre) : null,
    },
    authors: {
      most: sized(authorGroups.slice(0, MAX_AUTHORS)),
      best: bestRated(MIN_RATED.author)(authorGroups).slice(0, MAX_AUTHORS),
      count: authorGroups.length,
      fresh,
    },
    decades: {
      bars: decadeGroups,
      best: bestRated(MIN_RATED.decade)(decadeGroups.filter((g) => g.key !== "earlier"))[0] ?? null,
      oldest: yearFact(byYear[0]),
      newest: yearFact(byYear[byYear.length - 1]),
    },
    length: {
      bars: sized(
        LENGTHS.map((l) =>
          group(
            l.key,
            l.label,
            paged.filter((b) => b.pages! >= l.from && b.pages! <= l.to),
            l.key === "under-200" ? l.label : `${l.label} pages`,
          ),
        ),
      ),
      averagePages: paged.length > 0 ? Math.round(paged.reduce((n, b) => n + b.pages!, 0) / paged.length) : null,
      longest: longest
        ? { id: longest.id, title: longest.title, detail: `${formatCount(longest.pages!)} pages` }
        : null,
      formats,
    },
    library: Object.fromEntries(finished.filter((b) => named.has(b.id)).map((b) => [b.id, b])),
  };
}

export const NUMBERS_CHARTS = ["all", "rating", "genre", "author", "decade", "length", "format"] as const;
export type NumbersChart = (typeof NUMBERS_CHARTS)[number];
export const isNumbersChart = (v: unknown): v is NumbersChart => NUMBERS_CHARTS.some((c) => c === v);

/** The group a tap opened: which chart it is in, and its key there. Null when nothing fits. */
export function numbersGroup(numbers: BookNumbers, chart: NumbersChart, key: string): NumbersGroup | null {
  const find = (groups: readonly (NumbersGroup | null)[]) => groups.find((g) => g?.key === key) ?? null;
  switch (chart) {
    case "all":
      return numbers.all;
    case "rating":
      return find([...numbers.ratings.bars, numbers.ratings.unrated]);
    case "genre":
      return find([...numbers.genres.most, numbers.genres.none]);
    case "author":
      return find([...numbers.authors.most, ...numbers.authors.best, numbers.authors.fresh]);
    case "decade":
      return find(numbers.decades.bars);
    case "length":
      return find(numbers.length.bars);
    case "format":
      return find(numbers.length.formats);
  }
}

/** The books of a group, as the page lists them. */
export const groupBooks = (numbers: BookNumbers, group: NumbersGroup, order: BookOrder = "rating"): NumbersBook[] =>
  orderedBooks(
    group.ids.map((id) => numbers.library[id]).filter((b): b is NumbersBook => !!b),
    order,
  );

/** "18 paper · 14 ebook · 10 audiobook". */
export const formatsLine = (numbers: BookNumbers): string =>
  numbers.length.formats.map((g) => `${formatCount(g.books)} ${g.label.toLowerCase()}`).join(" · ");

/** The few lines a card or a profile shows before the page is opened. */
export interface NumbersTeaser {
  scope: NumbersScope;
  books: number;
  /** Up to three genres, most read first. */
  genres: { slug: string; label: string; books: number }[];
  author: { name: string; books: number } | null;
  average: number | null;
}

/** Null when there is nothing finished to count. */
export function numbersTeaser(numbers: BookNumbers): NumbersTeaser | null {
  if (numbers.all.books === 0) return null;
  const author = numbers.authors.most[0];
  return {
    scope: numbers.scope,
    books: numbers.all.books,
    genres: numbers.genres.most.slice(0, 3).map((g) => ({ slug: g.key, label: g.label, books: g.books })),
    // One book by somebody isn't "most read".
    author: author && author.books > 1 ? { name: author.label, books: author.books } : null,
    average: numbers.all.average,
  };
}

/**
 * The same few lines straight from a shelf that is already loaded (a profile's), so the
 * profile asks the database nothing more for them. `thisYear` is the viewer's year.
 */
export function shelfTeaser(shelf: readonly NumbersCopy[], thisYear: number): NumbersTeaser | null {
  const books = finishedBooks(shelf);
  return numbersTeaser(bookNumbers(books, pickScope(null, books, thisYear)));
}

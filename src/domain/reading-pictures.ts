/**
 * Three pictures drawn as things a reader owns, not as a panel of numbers (the fourth of them
 * is the library card, src/domain/share-card.ts):
 *
 * - the bookmark: what you read today, on a ribbon cut out of its background, so it goes over
 *   your own photo in a story;
 * - the stack: your latest finishes lying on a table, each spine as thick as its page count
 *   makes it, beside a ruler that measures them;
 * - the top shelf: your best-rated books on a bookcase, first place at the top.
 *
 * This module holds the wording and the arithmetic; src/lib/reading-pictures.tsx draws them.
 * None names the reader, and a private book is never on one (its pages still count toward
 * today). Mirrored by ReadingPictures in the iPhone app (the labels and notes only: the
 * pictures always come from the website).
 */

import { amountPercent } from "./progress";
import { ratingStars, type YearShelfRow } from "./share-card";
import { formatCount, formatHours, type DayActivity } from "./stats";
import { fallbackPalette, spinePages, spinePaint, spineStyle, spineText, surname, titleHash, type SpinePalette, type SpineStyle } from "./spines";

/** A finished copy with what a spine or a shelf needs on top of what the year picture reads. */
export interface FinishedCopy extends YearShelfRow {
  bookId: string;
  author: string | null;
  /** The genre its spine's type follows: the reader's own pick, else the catalog's. */
  genre: string | null;
}

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];

// ---------------------------------------------------------------------------
// Bookmark
// ---------------------------------------------------------------------------

/** One copy read today: how far it moved and what it is. */
export interface BookmarkBook {
  title: string;
  coverUrl: string | null;
  /** Furthest point before today and now, 0 to 100, rounded down as everywhere. */
  from: number;
  to: number;
}

export interface BookmarkCardData {
  /** "42" / "pages today", "1h 20m" / "listened today". */
  amount: string;
  label: string;
  /** The book most of it was read in, or null when that is private (or its log is gone). */
  book: BookmarkBook | null;
  /** Other books read today, private ones left out. */
  others: number;
}

/** A copy's day, as `bookmarkCardData` weighs it. */
export interface CopyDay {
  title: string;
  coverUrl: string | null;
  hidden: boolean;
  day: DayActivity;
  /** The furthest it was read today. */
  to: number;
}

/**
 * What a day of reading is called: the pages read and heard, as the Today ring counts them;
 * a day of only listening says its time, which is how a listener thinks of it; and a book
 * with no page count gives its percent. Null when nothing was read.
 */
export function dayHeadline(day: DayActivity | undefined): { amount: string; label: string } | null {
  if (!day) return null;
  if (day.pages <= 0 && day.seconds >= 60) return { amount: formatHours(day.seconds), label: "listened today" };
  const pages = day.pages + day.listenedPages;
  if (pages > 0) return { amount: formatCount(pages), label: pages === 1 ? "page today" : "pages today" };
  if (day.percent >= 1) return { amount: `${amountPercent(day.percent)}%`, label: "read today" };
  if ((day.minutes ?? 0) > 0) return { amount: formatHours(day.minutes! * 60), label: "read today" };
  return null;
}

/** Null when nothing was read today. */
export function bookmarkCardData(today: DayActivity | undefined, copies: readonly CopyDay[]): BookmarkCardData | null {
  const headline = dayHeadline(today);
  if (!headline) return null;
  const effort = (c: CopyDay) => c.day.pages + c.day.listenedPages || c.day.percent;
  const shown = copies.filter((c) => !c.hidden).sort((a, b) => effort(b) - effort(a));
  const [book] = shown;
  return {
    ...headline,
    book: book
      ? {
          title: book.title,
          coverUrl: book.coverUrl,
          from: Math.floor(Math.max(0, book.to - book.day.percent) + 1e-6),
          to: Math.floor(Math.min(100, book.to) + 1e-6),
        }
      : null,
    others: Math.max(0, shown.length - 1),
  };
}

/** Under the bar: "61% to 76%", "Finished", or where the book is when the day moved it under 1%. */
export function bookmarkProgress(book: BookmarkBook): string {
  if (book.to >= 100) return "Finished today";
  return book.from < book.to ? `${book.from}% to ${book.to}%` : `${book.to}% read`;
}

/** "and 1 more book", or null when one book was read. */
export function bookmarkOthers(others: number): string | null {
  return others > 0 ? `and ${others} more ${others === 1 ? "book" : "books"}` : null;
}

// ---------------------------------------------------------------------------
// The stack
// ---------------------------------------------------------------------------

/** The most books on a stack. */
export const STACK_BOOKS = 7;

export interface StackBook {
  title: string;
  /** The author's surname, or null when there's none. */
  author: string | null;
  /** Real thickness, by the rule the bookcase's spines use (pages / 444 + 0.06). */
  inches: number;
  /** How long its spine is, as a share of the longest: books aren't all the same height. */
  length: number;
  style: SpineStyle;
  palette: SpinePalette;
}

export interface StackCardData {
  /** Newest first: the last one finished lies on top. */
  books: StackBook[];
  inches: number;
  pages: number;
  /** Months of the first and last finish, "2026-11". */
  from: string;
  to: string;
}

/** A book's thickness in inches. */
export const bookInches = (pages: number) => pages / 444 + 0.06;

/**
 * The latest finishes as a stack. Comic issues are left out: a stapled issue has no spine.
 * `palettes` are the colors kept for each cover; a cover not read yet gets a cloth color.
 * `most`: a shelf holds more than a stack does (the Apple Wallet card).
 */
export function stackCardData(rows: readonly FinishedCopy[], palettes: Readonly<Record<string, SpinePalette>> = {}, most = STACK_BOOKS): StackCardData | null {
  const picked = stackRows(rows, most);
  if (!picked.length) return null;
  const books = picked.map((r): StackBook => ({
    title: spineText(r.title) || "Untitled",
    author: surname(r.author),
    inches: bookInches(spinePages(r.pages, null)),
    length: 0.8 + 0.2 * titleHash(r.title),
    style: spineStyle(r.genre),
    // Toned as on the bookcase, so the same book is the same color in both.
    palette: spinePaint((r.coverUrl && palettes[r.coverUrl]) || fallbackPalette(r.title)),
  }));
  return {
    books,
    inches: books.reduce((sum, b) => sum + b.inches, 0),
    pages: picked.reduce((sum, r) => sum + spinePages(r.pages, null), 0),
    from: picked[picked.length - 1].finishedOn!.slice(0, 7),
    to: picked[0].finishedOn!.slice(0, 7),
  };
}

/** The rows a stack is made of, newest first (so their covers' colors can be fetched first). */
export function stackRows(rows: readonly FinishedCopy[], most = STACK_BOOKS): FinishedCopy[] {
  return rows
    .filter((r) => r.status === "finished" && r.finishedOn && !r.hidden && !r.isIssue)
    .sort((a, b) => (a.finishedOn! < b.finishedOn! ? 1 : a.finishedOn! > b.finishedOn! ? -1 : 0))
    .slice(0, most);
}

const COUNT_WORDS = ["", "", "two", "three", "four", "five", "six", "seven"];

export function stackEyebrow(count: number): string {
  return count === 1 ? "My latest finish" : `My last ${COUNT_WORDS[count] ?? count} finishes`;
}

/** "6.3 inches" on one line, "of books" on the next. */
export function stackHeadline(inches: number): [string, string] {
  const shown = inches.toFixed(1);
  return [shown === "1.0" ? "1 inch" : `${shown} inches`, "of books"];
}

/** "2,621 pages, November to December" */
export function stackLine(d: Pick<StackCardData, "pages" | "from" | "to">): string {
  const month = (key: string, year: boolean) => `${MONTHS[Number(key.slice(5, 7)) - 1]}${year ? ` ${key.slice(0, 4)}` : ""}`;
  const years = d.from.slice(0, 4) !== d.to.slice(0, 4);
  const when = d.from === d.to ? month(d.to, false) : `${month(d.from, years)} to ${month(d.to, years)}`;
  return `${formatCount(d.pages)} ${d.pages === 1 ? "page" : "pages"}, ${when}`;
}

// ---------------------------------------------------------------------------
// Top shelf
// ---------------------------------------------------------------------------

/** First place alone, then two, then four. */
export const TOP_SHELF_ROWS = [1, 2, 4] as const;
export const TOP_SHELF_BOOKS = 7;
/** A shelf of favorites needs a few to choose from. */
export const TOP_SHELF_MIN = 3;

export interface TopShelfBook {
  title: string;
  coverUrl: string | null;
  /** 1 to 10 (half stars). */
  rating: number;
}

export interface TopShelfCardData {
  /** Best first; the most recently finished wins a tie. */
  books: TopShelfBook[];
  /** Books finished, all time. */
  outOf: number;
}

export function topShelfCardData(rows: readonly FinishedCopy[], outOf: number): TopShelfCardData | null {
  const books = rows
    .filter((r) => r.status === "finished" && ratingStars(r.rating) > 0 && !r.hidden && !r.isIssue)
    .sort((a, b) => b.rating! - a.rating! || ((a.finishedOn ?? "") < (b.finishedOn ?? "") ? 1 : (a.finishedOn ?? "") > (b.finishedOn ?? "") ? -1 : 0))
    .slice(0, TOP_SHELF_BOOKS)
    .map((r) => ({ title: r.title, coverUrl: r.coverUrl, rating: r.rating! }));
  if (books.length < TOP_SHELF_MIN) return null;
  return { books, outOf: Math.max(outOf, books.length) };
}

/** The books of each shelf, top down; an empty shelf is left off. */
export function topShelfRows<T>(books: readonly T[]): T[][] {
  const rows: T[][] = [];
  let at = 0;
  for (const size of TOP_SHELF_ROWS) {
    if (at >= books.length) break;
    rows.push(books.slice(at, at + size));
    at += size;
  }
  return rows;
}

export const TOP_SHELF_TITLE = "My top shelf";
export const TOP_SHELF_PLACES = ["1st", "2nd", "3rd"] as const;

export function topShelfLine(outOf: number): string {
  return `The best of ${formatCount(outOf)} books`;
}

// ---------------------------------------------------------------------------
// Where they're made
// ---------------------------------------------------------------------------

export const READING_PICTURES = {
  bookmark: {
    label: "Today's bookmark",
    note: "It has no background. Copy it, then paste it over a photo in your story.",
    alt: "A bookmark with what you read today, to put over your own photo",
  },
  stack: {
    label: "My latest finishes, stacked",
    note: "Each spine is as thick as its page count makes the book. Private books stay off.",
    alt: "Your latest finished books as a stack of spines beside a ruler",
  },
  top_shelf: {
    label: "My top shelf",
    note: "Your best-rated books. When two have the same stars, the one you finished last goes first. Private books stay off.",
    alt: "Your best-rated books on a bookcase",
  },
} as const;

export type ReadingPicture = keyof typeof READING_PICTURES;

/**
 * The pictures worth offering: a bookmark once something is read today, a stack once a book is
 * finished, a top shelf once there are enough finished to rank (the picture asks for the
 * ratings when they're missing).
 */
export function readingPicturesFor({ today, finished }: { today: DayActivity | undefined; finished: number }): ReadingPicture[] {
  return [...(dayHeadline(today) ? (["bookmark"] as const) : []), ...(finished > 0 ? (["stack"] as const) : []), ...(finished >= TOP_SHELF_MIN ? (["top_shelf"] as const) : [])];
}

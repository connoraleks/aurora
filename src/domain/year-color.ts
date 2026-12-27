/**
 * A year in color: a picture with a square for every day, in the color of the book the reader
 * was reading. This module picks each day's book and holds the words; src/lib/reading-pictures.tsx
 * draws it from the colors kept for each cover. Mirrored on iPhone in
 * ios/Aurora/Domain/YearColor.swift (the words and when to offer it only).
 *
 * Which days a book has:
 * - a book logged in Book Worms has the days something of it was read, by the same rules as
 *   Stats (dailyActivity), and no others;
 * - a book brought in finished (an import, "Already read") has the days from its start to its
 *   finish, or only the day it was finished when nobody knows when it was started.
 * Logged days win over those, and a shorter book over a longer one it was read alongside.
 */

import { chroma, contrast, mixColors, parseHex, toHex } from "./color";
import type { SpinePalette } from "./spines";
import { addDays, dayEffort, daysBetween, formatCount, type DayActivity } from "./stats";

export interface ColorCopy {
  title: string;
  palette: SpinePalette;
  /** Private: its days are counted, but drawn plain, and it is never named. */
  hidden: boolean;
  /** What was logged of it, by day. */
  days: ReadonlyMap<string, DayActivity>;
  startedOn: string | null;
  /** Set only on a book that is over (finished or set aside). */
  finishedOn: string | null;
}

export interface YearColorData {
  year: number;
  /** Today when the year isn't over, else its last day: later squares are only outlined. */
  until: string;
  /** What each day is painted with, by date; null is a day in a private book. Other days are blank. */
  days: ReadonlyMap<string, SpinePalette | null>;
  /** Books finished in the year. */
  books: number;
  /** The book with the most days, when one stands out. */
  most: { title: string; palette: SpinePalette; days: number } | null;
}

/** A book that took longer than this has only its finish day: the dates say little by then (as the reader portrait has it). */
const LONGEST_SPAN = 365;

export function yearColorData({ year, today, copies, books }: { year: number; today: string; copies: readonly ColorCopy[]; books: number }): YearColorData | null {
  const from = `${year}-01-01`;
  const last = `${year}-12-31`;
  const until = today < last ? today : last;
  if (until < from) return null;

  const winner = new Map<string, { copy: ColorCopy; logged: boolean; weight: number }>();
  const claim = (day: string, copy: ColorCopy, logged: boolean, weight: number) => {
    if (day < from || day > until) return;
    const now = winner.get(day);
    // A shared book beats a private one read the same day: the square then has a color to show.
    const better = !now || (now.logged !== logged ? logged : now.copy.hidden !== copy.hidden ? now.copy.hidden : weight > now.weight);
    if (better) winner.set(day, { copy, logged, weight });
  };
  for (const copy of copies) {
    if (copy.days.size) {
      for (const [day, activity] of copy.days) claim(day, copy, true, dayEffort(activity) || (activity.minutes ?? 0) / 1000);
    } else if (copy.finishedOn) {
      const span = copy.startedOn && copy.startedOn <= copy.finishedOn ? daysBetween(copy.startedOn, copy.finishedOn) : 0;
      const start = span > 0 && span <= LONGEST_SPAN ? copy.startedOn! : copy.finishedOn;
      for (let day = start < from ? from : start; day <= copy.finishedOn && day <= until; day = addDays(day, 1)) claim(day, copy, false, -daysBetween(start, copy.finishedOn));
    }
  }
  if (!winner.size) return null;

  const counts = new Map<ColorCopy, number>();
  for (const { copy } of winner.values()) if (!copy.hidden) counts.set(copy, (counts.get(copy) ?? 0) + 1);
  const [first, second] = [...counts].sort((a, b) => b[1] - a[1]);
  return {
    year,
    until,
    days: new Map([...winner].map(([day, { copy }]) => [day, copy.hidden ? null : copy.palette])),
    books,
    most: first && first[1] >= 3 && first[1] > (second?.[1] ?? 0) ? { title: first[0].title, palette: first[0].palette, days: first[1] } : null,
  };
}

/** How much a square has to stand out from what's behind it. */
const STANDS_OUT = 1.7;

/**
 * A book's color on the picture: the livelier of its cover's two, since a wall of black and
 * cream covers would be a gray year. Moved away from the ground when it would sink into it.
 */
export function squareColor(palette: SpinePalette, ground: string): string {
  const [base, accent, behind] = [parseHex(palette.base)!, parseHex(palette.accent)!, parseHex(ground)!];
  let color = chroma(accent) > chroma(base) + 0.15 ? accent : base;
  const away = parseHex(contrast(behind, [0, 0, 0]) > contrast(behind, [255, 255, 255]) ? "#000000" : "#ffffff")!;
  for (let step = 0; contrast(color, behind) < STANDS_OUT && step < 20; step++) color = mixColors(color, away, 0.08);
  return toHex(color);
}

// ---------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------

export const yearColorTitle = (year: number) => `My ${year} in color`;
export const YEAR_COLOR_LINE = "A square for every day, in the color of the book I was reading.";

export const yearColorDays = (d: Pick<YearColorData, "days">) => ({ amount: formatCount(d.days.size), label: d.days.size === 1 ? "day with a book" : "days with a book" });
export const yearColorBooks = (d: Pick<YearColorData, "books">) => (d.books > 0 ? { amount: formatCount(d.books), label: d.books === 1 ? "book finished" : "books finished" } : null);

export const YEAR_COLOR = {
  note: "Days come from what you logged and, for books you brought in, from their start and finish dates. Days in a private book are plain.",
  alt: "Your year as a square for every day, colored by the book you were reading",
} as const;

/** Before this many, the picture is mostly blank squares. */
export const YEAR_COLOR_MIN_DAYS = 30;
export const YEAR_COLOR_MIN_BOOKS = 5;

/**
 * The years worth offering: this one once it has enough in it, and in January last year too.
 * All Stats knows of last year is what's been read and finished in all, so that decides it.
 */
export function yearColorYears({ today, year, allTime }: { today: string; year: { activeDays: number; booksFinished: number }; allTime: { activeDays: number; booksFinished: number } }): number[] {
  const enough = (n: { activeDays: number; booksFinished: number }) => n.activeDays >= YEAR_COLOR_MIN_DAYS || n.booksFinished >= YEAR_COLOR_MIN_BOOKS;
  const now = Number(today.slice(0, 4));
  return [...(today.slice(5, 7) === "01" && enough(allTime) ? [now - 1] : []), ...(enough(year) ? [now] : [])];
}

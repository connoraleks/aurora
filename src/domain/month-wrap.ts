/**
 * Monthly wrap: a month of reading as a picture to share, where the reader picks which
 * numbers go on it. One of the share pictures (src/domain/share-card.ts, kind "month"), drawn
 * by the website for both the site and the iPhone app, so this module holds the numbers and
 * every word; the app only lists the choices (ios/Aurora/Domain/MonthWrap.swift).
 *
 * Books count by their finish date, imports included, as on the year picture. Pages, time
 * listened, days, the streak and the biggest day come from what was logged, in the reader's
 * time zone, so an import never adds to them.
 */

import { shortDay } from "./days";
import { type BookCover, type YearShelfRow } from "./share-card";
import { addDays, formatCount, formatHours, type DayActivity } from "./stats";

/** The numbers a wrap can show, in the order they are offered and drawn. */
export const WRAP_STATS = ["books", "pages", "hours", "days", "streak", "best_day", "top_rated"] as const;
export type WrapStat = (typeof WRAP_STATS)[number];

/** How many a picture holds. */
export const WRAP_STATS_MAX = 4;
/** Covers along the bottom, most recently finished first. */
export const WRAP_COVERS = { square: 7, tall: 5 } as const;
/** How far back a wrap can be made: this month and the eleven before it. */
export const WRAP_MONTHS = 12;

export const WRAP_STAT_NAMES: Record<WrapStat, string> = {
  books: "Books finished",
  pages: "Pages read",
  hours: "Time listened",
  days: "Days read",
  streak: "Longest streak",
  best_day: "Biggest day",
  top_rated: "Top rated book",
};

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const MONTH = /^\d{4}-(0[1-9]|1[0-2])$/;

export function isWrapMonth(month: unknown): month is string {
  return typeof month === "string" && MONTH.test(month);
}

/** "November 2026" for "2026-11". */
export function wrapMonthTitle(month: string): string {
  return `${MONTHS[Number(month.slice(5, 7)) - 1]} ${month.slice(0, 4)}`;
}

/** The months a wrap can be made for, newest first: the month of `today` and the eleven before. */
export function wrapMonths(today: string, count = WRAP_MONTHS): string[] {
  let year = Number(today.slice(0, 4));
  let month = Number(today.slice(5, 7));
  const out: string[] = [];
  for (let i = 0; i < count; i++) {
    out.push(`${year}-${String(month).padStart(2, "0")}`);
    month--;
    if (month === 0) {
      month = 12;
      year--;
    }
  }
  return out;
}

/** The last day of a month: "2026-02-28". */
export function wrapMonthEnd(month: string): string {
  const year = Number(month.slice(0, 4));
  const next = Number(month.slice(5, 7));
  // Day 0 of the next month is the last day of this one.
  return new Date(Date.UTC(year, next, 0)).toISOString().slice(0, 10);
}

export interface MonthWrapData {
  /** YYYY-MM */
  month: string;
  /** Books finished in the month, imported history included. Single comic issues are apart. */
  books: number;
  issues: number;
  /** Pages read and heard (listening counted as pages) on the month's days. */
  pages: number;
  /** Time listened on the month's days. */
  seconds: number;
  /** Days with any reading logged. */
  days: number;
  /** The longest run of reading days inside the month. */
  streak: number;
  bestDay: { date: string; pages: number } | null;
  /** The month's best-rated book (latest wins a tie), when any was rated. */
  topRated: { title: string; rating: number } | null;
  /** Covers of the month's books, most recently finished first. */
  covers: BookCover[];
}

/**
 * A month's numbers from the shelf and the reader's days. Null when the month holds nothing:
 * no book finished and no reading logged.
 */
export function monthWrapData(
  rows: readonly YearShelfRow[],
  days: ReadonlyMap<string, DayActivity>,
  month: string,
  /** Days marked as read after the fact: they carry the longest streak, and count for nothing else. */
  fixed: ReadonlySet<string> = new Set(),
): MonthWrapData | null {
  const from = `${month}-01`;
  const to = wrapMonthEnd(month);
  const done = rows
    .filter((r) => r.status === "finished" && r.finishedOn && r.finishedOn >= from && r.finishedOn <= to)
    .sort((a, b) => (a.finishedOn! < b.finishedOn! ? 1 : a.finishedOn! > b.finishedOn! ? -1 : 0));
  const books = done.filter((r) => !r.isIssue);

  let pages = 0;
  let seconds = 0;
  let active = 0;
  let run = 0;
  let streak = 0;
  let best: { date: string; pages: number } | null = null;
  for (let date = from; date <= to; date = addDays(date, 1)) {
    const day = days.get(date);
    if (!day) {
      run = fixed.has(date) ? run + 1 : 0;
      streak = Math.max(streak, run);
      continue;
    }
    active++;
    run++;
    streak = Math.max(streak, run);
    const read = day.pages + day.listenedPages;
    pages += read;
    seconds += day.seconds;
    if (Math.round(read) >= 1 && (!best || read > best.pages)) best = { date, pages: read };
  }
  if (!done.length && !active) return null;

  // Newest first, so the latest of equal ratings wins.
  const rated = books.filter((r) => r.rating != null && !r.hidden);
  const top = rated.reduce<YearShelfRow | null>((leader, r) => (!leader || r.rating! > leader.rating! ? r : leader), null);
  return {
    month,
    books: books.length,
    issues: done.length - books.length,
    pages: Math.round(pages),
    seconds,
    days: active,
    streak,
    bestDay: best && { date: best.date, pages: Math.round(best.pages) },
    topRated: top ? { title: top.title, rating: top.rating! } : null,
    covers: books.flatMap((r) => (r.coverUrl && !r.hidden ? [{ title: r.title, url: r.coverUrl }] : [])),
  };
}

/** One number on the picture: the figure, then the words under it. */
export interface WrapTile {
  stat: WrapStat;
  value: string;
  label: string;
}

const clipTitle = (title: string, max: number) => (title.length > max ? `${title.slice(0, max - 1).trimEnd()}…` : title);

/** How a number reads on the picture, or null when the month has nothing for it. */
export function wrapTile(d: MonthWrapData, stat: WrapStat): WrapTile | null {
  switch (stat) {
    case "books":
      return d.books > 0 ? { stat, value: formatCount(d.books), label: d.books === 1 ? "book finished" : "books finished" } : null;
    case "pages":
      return d.pages > 0 ? { stat, value: formatCount(d.pages), label: d.pages === 1 ? "page read" : "pages read" } : null;
    case "hours":
      return d.seconds >= 60 ? { stat, value: formatHours(d.seconds), label: "listened" } : null;
    case "days":
      return d.days > 0 ? { stat, value: formatCount(d.days), label: d.days === 1 ? "day read" : "days read" } : null;
    case "streak":
      // One day isn't a streak worth a line.
      return d.streak >= 2 ? { stat, value: formatCount(d.streak), label: "days in a row" } : null;
    case "best_day":
      return d.bestDay ? { stat, value: formatCount(d.bestDay.pages), label: `${d.bestDay.pages === 1 ? "page" : "pages"} on ${shortDay(d.bestDay.date)}` } : null;
    case "top_rated":
      return d.topRated ? { stat, value: clipTitle(d.topRated.title, 44), label: "top rated" } : null;
  }
}

/** The numbers this month can show, in the usual order. */
export function wrapAvailable(d: MonthWrapData): WrapStat[] {
  return WRAP_STATS.filter((s) => wrapTile(d, s) != null);
}

/**
 * The numbers to draw from what the reader asked for: known ones the month has, one of each,
 * in the usual order, up to the picture's room. With nothing asked (or nothing usable), the
 * first few the month has.
 */
export function pickWrapStats(d: MonthWrapData, asked: readonly unknown[] | null | undefined): WrapStat[] {
  const available = wrapAvailable(d);
  const wanted = available.filter((s) => asked?.includes(s));
  return (wanted.length ? wanted : available).slice(0, WRAP_STATS_MAX);
}

/** One month in the list a reader picks from: what each number would say. */
export interface MonthWrapSummary {
  month: string;
  title: string;
  stats: { stat: WrapStat; name: string; text: string }[];
  /** True when the month has covers to show. */
  hasCovers: boolean;
}

/** "4 books finished", "1,240 pages read", "Top rated: Piranesi". */
export function wrapStatText(tile: WrapTile): string {
  return tile.stat === "top_rated" ? `Top rated: ${tile.value}` : `${tile.value} ${tile.label}`;
}

export function monthWrapSummary(d: MonthWrapData): MonthWrapSummary {
  return {
    month: d.month,
    title: wrapMonthTitle(d.month),
    stats: wrapAvailable(d).map((stat) => ({ stat, name: WRAP_STAT_NAMES[stat], text: wrapStatText(wrapTile(d, stat)!) })),
    hasCovers: d.covers.length > 0,
  };
}

/**
 * The month a reader most likely wants: in a month's first week, the month just ended (when it
 * has anything); otherwise the newest month with anything in it. `months` is newest first.
 */
export function defaultWrapMonth(months: readonly string[], today: string): string | null {
  const last = wrapMonths(today, 2)[1];
  if (Number(today.slice(8, 10)) <= WRAP_FIRST_WEEK && months.includes(last)) return last;
  return months[0] ?? null;
}
/** Days into a new month that the picker still opens on the month before. */
export const WRAP_FIRST_WEEK = 7;

/** The numbers a month's picture starts with: the first few it has. */
export function defaultWrapPicks(available: readonly WrapStat[]): WrapStat[] {
  return available.slice(0, WRAP_STATS_MAX);
}

/**
 * Ticking a number on or off. A full picture takes no more, and the last number can't be taken
 * off (a picture with none would fall back to the usual ones). Kept in the usual order.
 */
export function toggleWrapStat(picked: readonly WrapStat[], stat: WrapStat): WrapStat[] {
  if (picked.includes(stat)) return picked.length > 1 ? picked.filter((s) => s !== stat) : [...picked];
  if (picked.length >= WRAP_STATS_MAX) return [...picked];
  return WRAP_STATS.filter((s) => s === stat || picked.includes(s));
}

/** Whether a number's box can be changed right now. */
export function canToggleWrapStat(picked: readonly WrapStat[], stat: WrapStat): boolean {
  return picked.includes(stat) ? picked.length > 1 : picked.length < WRAP_STATS_MAX;
}

/** Above the month's name on the picture. */
export const WRAP_EYEBROW = "My month in books";


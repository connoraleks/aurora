/**
 * Reading history: a month as a calendar, and under each day the books read that day with
 * the log entries behind them. Pure TypeScript: the website's page and /api/v1/history
 * (for the iPhone app) share it, so both show the same days, shades and words.
 *
 * What a day amounts to is what its entries counted (public.reading_log), by the rule at the
 * top of ./stats: only new ground counts, so an entry that went back, or a book marked
 * finished with nothing logged before, is listed with nothing beside it.
 */

import type { ReadingFormat } from "./progress";
import { amountPercent } from "./progress";
import { addDays, dayLevel, formatCount, formatHours, weekday, type DayActivity, type HeatmapCell } from "./stats";

/** One log entry of public.reading_log. */
export interface LogRow {
  id: number;
  created_at: string;
  /** YYYY-MM-DD in the reader's time zone. */
  day: string;
  user_book_id: string;
  book_id: string;
  title: string;
  cover_url: string | null;
  format: ReadingFormat;
  percent: number | string;
  page: number | null;
  position_seconds: number | null;
  chapter_label: string | null;
  note: string | null;
  minutes: number | null;
  previous_page: number | null;
  counted_pages: number;
  counted_seconds: number;
  counted_listened_pages: number;
  counted_percent: number;
  counted_minutes: number;
}

/** An entry as the reading log's row draws it, on a book's page and here. */
export interface HistoryEntry {
  id: number;
  format: ReadingFormat;
  percent: number;
  page: number | null;
  position_seconds: number | null;
  chapter_label: string | null;
  note: string | null;
  created_at: string;
  minutes: number | null;
  /** The page of the entry before it in the same book, for "+22 pages". */
  previous_page: number | null;
}

export interface HistoryBook {
  userBookId: string;
  bookId: string;
  title: string;
  coverUrl: string | null;
  /** "42 pages · 35m read", or empty when the day's entries counted nothing new. */
  summary: string;
  /** Newest first. */
  entries: HistoryEntry[];
}

export interface HistoryDay {
  date: string;
  level: HeatmapCell["level"];
  /** Marked as read after the fact, to keep a streak: nothing was logged for it. */
  fixed: boolean;
  /** "64 pages · 1h 5m listened", "Nothing new counted" or "Marked as read to keep your streak". */
  summary: string;
  /** The book read most recently that day first. */
  books: HistoryBook[];
}

export interface HistoryMonth {
  /** YYYY-MM */
  month: string;
  today: string;
  /** The month of the reader's first entry (YYYY-MM), or this one if it is earlier: there is nothing to page back to before it. */
  firstMonth: string;
  /** "18 reading days", or "Nothing logged this month". */
  readingDays: string;
  /** What those days added up to: "412 pages · 6h 20m listened". Empty when it is nothing. */
  summary: string;
  /** Only the days with an entry or a streak fix, oldest first. */
  days: HistoryDay[];
}

const MONTH = /^\d{4}-(0[1-9]|1[0-2])$/;

export function isMonth(value: unknown): value is string {
  return typeof value === "string" && MONTH.test(value);
}

/** The month before or after (YYYY-MM). */
export function addMonths(month: string, months: number): string {
  const d = new Date(`${month}-01T00:00:00Z`);
  d.setUTCMonth(d.getUTCMonth() + months);
  return d.toISOString().slice(0, 7);
}

/** The last day of a month (YYYY-MM-DD). */
export function lastDayOf(month: string): string {
  return addDays(`${addMonths(month, 1)}-01`, -1);
}

/**
 * The month to show for what was asked: that month (or the month of a day), but never one
 * after this month. Anything else (nothing asked, a typo) is this month.
 */
export function monthToShow(asked: unknown, today: string): string {
  const now = today.slice(0, 7);
  const month = typeof asked === "string" && isMonth(asked.slice(0, 7)) && /^\d{4}-\d{2}(-\d{2})?$/.test(asked) ? asked.slice(0, 7) : now;
  return month > now ? now : month;
}

/**
 * A month as weeks, Monday first like the year of squares on Stats: each week is seven
 * dates, with null before the 1st and after the last day.
 */
export function monthGrid(month: string): (string | null)[][] {
  const first = `${month}-01`;
  const days = Number(lastDayOf(month).slice(8));
  const cells: (string | null)[] = Array.from({ length: weekday(first) }, () => null);
  for (let d = 0; d < days; d++) cells.push(addDays(first, d));
  while (cells.length % 7 !== 0) cells.push(null);
  return Array.from({ length: cells.length / 7 }, (_, w) => cells.slice(w * 7, w * 7 + 7));
}

interface Amount {
  pages: number;
  seconds: number;
  /** Timed minutes of reading on paper or a screen: listening already has its own time. */
  readMinutes: number;
  percent: number;
}

/** "42 pages · 1h 5m listened · 35m read"; a share of a book when its length isn't known; else empty. */
export function amountText({ pages, seconds, readMinutes, percent }: Amount): string {
  const parts: string[] = [];
  const whole = Math.round(pages);
  if (whole > 0) parts.push(`${formatCount(whole)} ${whole === 1 ? "page" : "pages"}`);
  if (Math.round(seconds / 60) > 0) parts.push(`${formatHours(seconds)} listened`);
  if (parts.length === 0 && percent > 0) parts.push(`${Math.max(1, amountPercent(percent))}% of the book`);
  if (Math.round(readMinutes) > 0) parts.push(`${formatHours(readMinutes * 60)} read`);
  return parts.join(" · ");
}

const NOTHING_COUNTED = "Nothing new counted";
const FIXED = "Marked as read to keep your streak";

function entryOf(row: LogRow): HistoryEntry {
  return {
    id: Number(row.id),
    format: row.format,
    percent: Number(row.percent),
    page: row.page,
    position_seconds: row.position_seconds,
    chapter_label: row.chapter_label,
    note: row.note,
    created_at: row.created_at,
    minutes: row.minutes,
    previous_page: row.previous_page,
  };
}

/** What an entry adds to the words beside its book and its day. */
function counted(row: LogRow): Amount {
  const audio = row.format === "audiobook";
  return {
    pages: row.counted_pages,
    // A timed listen that didn't move the place still took its time.
    seconds: audio ? row.counted_seconds || row.counted_minutes * 60 : 0,
    readMinutes: audio ? 0 : row.counted_minutes,
    percent: row.counted_percent,
  };
}

function add(sum: Amount, more: Amount) {
  sum.pages += more.pages;
  sum.seconds += more.seconds;
  sum.readMinutes += more.readMinutes;
  sum.percent += more.percent;
}

const nothing = (): Amount => ({ pages: 0, seconds: 0, readMinutes: 0, percent: 0 });

/**
 * A month of history from its log entries (newest first, as reading_log returns them) and the
 * days the reader marked as read. `firstDay` is the day of their first entry, if they have one.
 */
export function historyMonth(
  rows: readonly LogRow[],
  { month, today, fixedDays, firstDay }: { month: string; today: string; fixedDays: ReadonlySet<string>; firstDay: string | null },
): HistoryMonth {
  const from = `${month}-01`;
  const to = lastDayOf(month);
  const byDay = new Map<string, LogRow[]>();
  for (const row of rows) {
    if (row.day < from || row.day > to) continue;
    const list = byDay.get(row.day);
    if (list) list.push(row);
    else byDay.set(row.day, [row]);
  }

  const days: HistoryDay[] = [];
  const total = nothing();
  let activeDays = 0;
  const dates = new Set([...byDay.keys(), ...[...fixedDays].filter((d) => d >= from && d <= to)]);
  for (const date of [...dates].sort()) {
    const entries = byDay.get(date) ?? [];
    const activity: DayActivity = { date, pages: 0, seconds: 0, listenedPages: 0, percent: 0, minutes: 0 };
    const amount = nothing();
    const books = new Map<string, { rows: LogRow[]; amount: Amount }>();
    for (const row of entries) {
      activity.pages += row.counted_pages;
      activity.seconds += row.counted_seconds;
      activity.listenedPages += row.counted_listened_pages;
      activity.percent += row.counted_percent;
      activity.minutes! += row.counted_minutes;
      const book = books.get(row.user_book_id) ?? { rows: [], amount: nothing() };
      books.set(row.user_book_id, book);
      book.rows.push(row);
      add(book.amount, counted(row));
      add(amount, counted(row));
    }
    // Rounded as reading_days rounds a day, so this day shades as its square on Stats does.
    activity.pages = Math.round(activity.pages);
    activity.seconds = Math.round(activity.seconds);
    activity.listenedPages = Math.round(activity.listenedPages);
    activity.minutes = Math.round(activity.minutes ?? 0);
    const level = dayLevel(activity);
    if (level > 0) {
      // Whole pages a day, so the month says what its days add up to.
      add(total, { ...amount, pages: Math.round(amount.pages) });
      activeDays++;
    }
    // Shares of several books don't add up to anything: such a day says how many it was.
    const words =
      amountText({ ...amount, percent: books.size === 1 ? amount.percent : 0 }) ||
      (amount.percent > 0 ? `Read from ${books.size} books` : entries.length === 0 ? FIXED : NOTHING_COUNTED);
    days.push({
      date,
      level,
      fixed: fixedDays.has(date) && level === 0,
      summary: words,
      books: [...books.values()].map(({ rows: bookRows, amount: bookAmount }) => ({
        userBookId: bookRows[0].user_book_id,
        bookId: bookRows[0].book_id,
        title: bookRows[0].title,
        coverUrl: bookRows[0].cover_url,
        summary: amountText(bookAmount),
        entries: bookRows.map(entryOf),
      })),
    });
  }


  return {
    month,
    today,
    firstMonth: (firstDay ?? today).slice(0, 7) < month ? (firstDay ?? today).slice(0, 7) : month,
    readingDays: activeDays === 0 ? "Nothing logged this month" : `${activeDays} reading ${activeDays === 1 ? "day" : "days"}`,
    summary: amountText({ ...total, percent: 0 }),
    days,
  };
}

/**
 * The day a month opens on: the day asked for when it is in the month and not after today,
 * else today in this month, else the last day of the month with anything on it, else its 1st.
 */
export function dayToShow(history: HistoryMonth, asked?: string | null): string {
  const { month, today } = history;
  if (asked && /^\d{4}-\d{2}-\d{2}$/.test(asked) && asked >= `${month}-01` && asked <= lastDayOf(month) && asked <= today) return asked;
  if (today.slice(0, 7) === month) return today;
  return history.days.at(-1)?.date ?? `${month}-01`;
}

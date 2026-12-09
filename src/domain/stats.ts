/**
 * Reading stats from the progress log: daily activity, streaks, a year heatmap and
 * yearly totals. Pure TypeScript, so the web app and /api/v1 share it.
 *
 * Every progress entry is a position, not an amount, so what was read on a day is the
 * change in position since the reader's previous entry for that book. A move backwards
 * (a correction) counts as nothing, and the next entry is measured from the corrected spot.
 */

import type { ReadingFormat } from "./progress";

export type ReadingSource = "manual" | "in_app" | "goodreads" | "storygraph" | "hardcover";

export interface StatEvent {
  userBookId: string;
  format: ReadingFormat;
  percent: number;
  source: ReadingSource;
  createdAt: string;
}

/** The size of the reader's copy, used to turn percent into pages or listening time. */
export interface StatCopy {
  pages: number | null;
  seconds: number | null;
}

export interface DayActivity {
  /** YYYY-MM-DD in the reader's time zone. */
  date: string;
  pages: number;
  seconds: number;
  /** Percent of a book moved through, summed across books. */
  percent: number;
}

// Bulk imports land as one big jump on the import date; they say nothing about that day.
const IMPORTED: ReadonlySet<ReadingSource> = new Set(["goodreads", "storygraph", "hardcover"]);

const dayFormatters = new Map<string, Intl.DateTimeFormat>();

/** The calendar date (YYYY-MM-DD) of an instant in a time zone. */
export function dayKey(instant: string | Date, timeZone: string): string {
  let fmt = dayFormatters.get(timeZone);
  if (!fmt) {
    fmt = new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" });
    dayFormatters.set(timeZone, fmt);
  }
  return fmt.format(typeof instant === "string" ? new Date(instant) : instant);
}

/** Add days to a YYYY-MM-DD date. */
export function addDays(date: string, days: number): string {
  const d = new Date(`${date}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** 0 = Monday … 6 = Sunday. */
export function weekday(date: string): number {
  return (new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7;
}

/** Whole days from a to b (b - a). */
export function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

/**
 * What was read each day. Events may come in any order. Pages come from paper and ebook
 * entries when the copy's page count is known; listening time from audiobook entries when
 * its length is known. Percent is always counted.
 */
export function dailyActivity(
  events: readonly StatEvent[],
  copies: ReadonlyMap<string, StatCopy>,
  timeZone: string,
): Map<string, DayActivity> {
  const sorted = [...events].sort((a, b) => Date.parse(a.createdAt) - Date.parse(b.createdAt));
  const last = new Map<string, number>();
  const days = new Map<string, DayActivity>();

  for (const e of sorted) {
    const prev = last.get(e.userBookId) ?? 0;
    last.set(e.userBookId, e.percent);
    const delta = e.percent - prev;
    if (delta <= 0 || IMPORTED.has(e.source)) continue;

    const date = dayKey(e.createdAt, timeZone);
    const day = days.get(date) ?? { date, pages: 0, seconds: 0, percent: 0 };
    const copy = copies.get(e.userBookId);
    if (e.format === "audiobook") {
      if (copy?.seconds) day.seconds += (delta / 100) * copy.seconds;
    } else if (copy?.pages) {
      day.pages += (delta / 100) * copy.pages;
    }
    day.percent += delta;
    days.set(date, day);
  }

  for (const day of days.values()) {
    day.pages = Math.round(day.pages);
    day.seconds = Math.round(day.seconds);
    day.percent = Math.round(day.percent * 100) / 100;
  }
  return days;
}

export interface Streaks {
  /** Days in a row up to today, or up to yesterday if today has nothing logged yet. */
  current: number;
  longest: number;
  /** True when the current streak needs today's reading to continue. */
  atRisk: boolean;
}

export function streaks(activeDays: Iterable<string>, today: string): Streaks {
  const set = new Set(activeDays);
  const runFrom = (end: string) => {
    let n = 0;
    while (set.has(addDays(end, -n))) n++;
    return n;
  };

  const readToday = set.has(today);
  const current = readToday ? runFrom(today) : runFrom(addDays(today, -1));

  let longest = 0;
  for (const d of set) {
    if (set.has(addDays(d, -1))) continue; // not the start of a run
    let n = 1;
    while (set.has(addDays(d, n))) n++;
    longest = Math.max(longest, n);
  }
  return { current, longest, atRisk: current > 0 && !readToday };
}

/**
 * One number per day for the heatmap: pages, with a minute of listening counted as a page
 * (roughly how long a page takes), falling back to percent points when neither is known.
 */
export function dayEffort(day: DayActivity | undefined): number {
  if (!day) return 0;
  const effort = day.pages + day.seconds / 60;
  return effort > 0 ? effort : day.percent;
}

export function effortLevel(effort: number): 0 | 1 | 2 | 3 | 4 {
  if (effort <= 0) return 0;
  if (effort < 10) return 1;
  if (effort < 30) return 2;
  if (effort < 60) return 3;
  return 4;
}

export interface HeatmapCell {
  date: string;
  level: 0 | 1 | 2 | 3 | 4;
  day: DayActivity | null;
  /** After today; drawn empty. */
  future: boolean;
}

/** Weeks (Monday first) covering the last `weeks` weeks up to and including today's week. */
export function heatmap(days: ReadonlyMap<string, DayActivity>, today: string, weeks = 53): HeatmapCell[][] {
  const start = addDays(today, -weekday(today) - (weeks - 1) * 7);
  const grid: HeatmapCell[][] = [];
  for (let w = 0; w < weeks; w++) {
    const col: HeatmapCell[] = [];
    for (let d = 0; d < 7; d++) {
      const date = addDays(start, w * 7 + d);
      const day = days.get(date) ?? null;
      col.push({ date, day, level: effortLevel(dayEffort(day ?? undefined)), future: date > today });
    }
    grid.push(col);
  }
  return grid;
}

export interface ShelfStat {
  status: "want_to_read" | "reading" | "finished" | "did_not_finish";
  format: ReadingFormat | null;
  finishedOn: string | null;
  pages: number | null;
  seconds: number | null;
}

export interface PeriodTotals {
  pages: number;
  seconds: number;
  activeDays: number;
}

export function totalsBetween(days: ReadonlyMap<string, DayActivity>, from: string, to: string): PeriodTotals {
  const t = { pages: 0, seconds: 0, activeDays: 0 };
  for (const day of days.values()) {
    if (day.date < from || day.date > to) continue;
    t.pages += day.pages;
    t.seconds += day.seconds;
    t.activeDays++;
  }
  return t;
}

export interface YearSummary extends PeriodTotals {
  year: number;
  booksFinished: number;
  /** Pages in finished paper and ebook copies, and hours in finished audiobooks. */
  finishedPages: number;
  finishedSeconds: number;
  finishedByMonth: number[];
  finishedByFormat: Record<ReadingFormat | "unknown", number>;
  didNotFinish: number;
}

export function yearSummary(
  shelf: readonly ShelfStat[],
  days: ReadonlyMap<string, DayActivity>,
  year: number,
): YearSummary {
  const from = `${year}-01-01`;
  const to = `${year}-12-31`;
  const summary: YearSummary = {
    year,
    ...totalsBetween(days, from, to),
    booksFinished: 0,
    finishedPages: 0,
    finishedSeconds: 0,
    finishedByMonth: Array.from({ length: 12 }, () => 0),
    finishedByFormat: { physical: 0, ebook: 0, audiobook: 0, unknown: 0 },
    didNotFinish: 0,
  };
  for (const s of shelf) {
    if (!s.finishedOn || s.finishedOn < from || s.finishedOn > to) continue;
    if (s.status === "did_not_finish") {
      summary.didNotFinish++;
      continue;
    }
    if (s.status !== "finished") continue;
    summary.booksFinished++;
    summary.finishedByMonth[Number(s.finishedOn.slice(5, 7)) - 1]++;
    summary.finishedByFormat[s.format ?? "unknown"]++;
    if (s.format === "audiobook") summary.finishedSeconds += s.seconds ?? 0;
    else summary.finishedPages += s.pages ?? 0;
  }
  return summary;
}

/** "1,234" */
export function formatCount(n: number): string {
  return Math.round(n).toLocaleString("en-US");
}

/** "12h", "3h 20m", "45m" — listening totals. */
export function formatHours(seconds: number): string {
  const m = Math.round(seconds / 60);
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  const rest = m % 60;
  return h >= 10 || rest === 0 ? `${h}h` : `${h}h ${rest}m`;
}

export interface GoalPace {
  target: number;
  finished: number;
  /** 0–100, for the progress ring. */
  percent: number;
  /** Books ahead (+) or behind (-) of an even pace, rounded toward zero. */
  delta: number;
  status: "done" | "ahead" | "on_track" | "behind";
  /** Books a month needed from here to hit the target (0 once done). */
  perMonthNeeded: number;
}

function isLeap(year: number) {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

/** How a yearly goal is going on `today` (YYYY-MM-DD, in the goal's year). */
export function goalPace(target: number, finished: number, today: string): GoalPace {
  const year = Number(today.slice(0, 4));
  const dayOfYear = daysBetween(`${year}-01-01`, today) + 1;
  const expected = (target * dayOfYear) / (isLeap(year) ? 366 : 365);
  const raw = finished - expected;
  const delta = raw >= 0 ? Math.floor(raw) : Math.ceil(raw);
  const monthsLeft = 12 - Number(today.slice(5, 7)) + 1 - (Number(today.slice(8, 10)) - 1) / 31;
  const remaining = Math.max(0, target - finished);
  return {
    target,
    finished,
    percent: Math.min(100, Math.round((finished / target) * 100)),
    delta,
    status: finished >= target ? "done" : delta >= 1 ? "ahead" : delta <= -1 ? "behind" : "on_track",
    perMonthNeeded: remaining === 0 ? 0 : Math.round((remaining / Math.max(monthsLeft, 0.25)) * 10) / 10,
  };
}

export function describeGoalPace(p: GoalPace): string {
  switch (p.status) {
    case "done":
      return p.finished > p.target ? `Goal smashed, ${p.finished - p.target} over.` : "Goal reached!";
    case "ahead":
      return `${p.delta} ${p.delta === 1 ? "book" : "books"} ahead of schedule`;
    case "behind": {
      const left = p.target - p.finished;
      // In the last month, "13.5 a month" reads oddly; say what's left instead.
      if (p.perMonthNeeded >= left) return `${-p.delta} behind, ${left} to go before the year ends.`;
      return `${-p.delta} behind. About ${p.perMonthNeeded} a month gets you there.`;
    }
    default:
      return "Right on track";
  }
}

/**
 * Reading stats from the progress log: daily activity, streaks, a year heatmap and
 * yearly totals. Pure TypeScript, so the web app and /api/v1 share it.
 *
 * Every progress entry is a position, not an amount, so what was read on a day is how far
 * the reader got past the furthest point they had reached in that book. Going back (to
 * re-read a chapter, or because a reader app reopened at the start) counts as nothing,
 * and neither does returning to where they were: only new ground counts. After a book is
 * finished, a move back below 100% starts a re-read, measured from there.
 * A book whose first entry is the finish (marked finished without logging along the way,
 * usually a book read long before it was shelved) counts nothing: there's no telling
 * when it was read, and crediting the whole book to today inflates time read and streaks.
 * To fix a mistaken entry, delete it; the furthest point is recomputed without it.
 */

import { addDays, daysBetween, dayKey, formatDay, weekday } from "./days";
import type { ReadingFormat } from "./progress";
import { amountPercent, wholePercent } from "./progress";
import { formatCount } from "./words";

// Where stats started them; their own files are domain/days.ts and domain/words.ts.
export { addDays, daysBetween, dayKey, formatCount, weekday };

export type ReadingSource = "manual" | "in_app" | "goodreads" | "storygraph" | "hardcover";

export interface StatEvent {
  userBookId: string;
  format: ReadingFormat;
  percent: number;
  source: ReadingSource;
  createdAt: string;
  /** How long the sitting took, when it was timed or typed in (progress_events.minutes). */
  minutes?: number | null;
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
  /**
   * Listening turned into pages: the share of the audiobook heard times the book's page count
   * (else DEFAULT_BOOK_PAGES), so hearing 10% of a 400-page book counts like reading 40 pages.
   */
  listenedPages: number;
  /** Percent of a book moved through, summed across books. */
  percent: number;
  /**
   * Time spent reading and listening, in minutes: a log's own minutes (the reading timer, or
   * typed in) when it has them, else the audiobook time it moved through. Reading on paper or
   * an e-reader without the timer adds none. Missing from data made before the timer.
   */
  minutes?: number;
}

/** Pages assumed for a book with no page count, as achievements and the league do. */
export const DEFAULT_BOOK_PAGES = 300;

// Bulk imports land as one big jump on the import date; they say nothing about that day.
const IMPORTED: ReadonlySet<ReadingSource> = new Set(["goodreads", "storygraph", "hardcover"]);

/**
 * What was read each day. Events may come in any order. Pages come from paper and ebook
 * entries when the copy's page count is known; listening time from audiobook entries when
 * its length is known, and listened pages from every audiobook entry (the share of the book
 * heard times its page count, else DEFAULT_BOOK_PAGES). Percent is always counted.
 */
export function dailyActivity(
  events: readonly StatEvent[],
  copies: ReadonlyMap<string, StatCopy>,
  timeZone: string,
): Map<string, DayActivity> {
  const sorted = [...events].sort((a, b) => Date.parse(a.createdAt) - Date.parse(b.createdAt));
  const furthest = new Map<string, number>();
  const days = new Map<string, DayActivity>();

  const dayOf = (e: StatEvent) => {
    const date = dayKey(e.createdAt, timeZone);
    const day = days.get(date) ?? { date, pages: 0, seconds: 0, listenedPages: 0, percent: 0, minutes: 0 };
    days.set(date, day);
    return day;
  };

  for (const e of sorted) {
    const imported = IMPORTED.has(e.source);
    // A timed sitting counts its time even when the place didn't move (see reading_days).
    const timed = !imported && e.minutes != null && e.minutes > 0 ? e.minutes : null;
    if (!furthest.has(e.userBookId) && e.percent >= 100) {
      furthest.set(e.userBookId, 100);
      if (timed != null) dayOf(e).minutes! += timed;
      continue;
    }
    let high = furthest.get(e.userBookId) ?? 0;
    // Back below the end of a finished book: a re-read, counted from where it restarts.
    if (high >= 100 && e.percent < 100) high = e.percent;
    furthest.set(e.userBookId, Math.max(high, e.percent));
    const delta = e.percent - high;
    if (imported) continue;
    if (delta <= 0) {
      if (timed != null) dayOf(e).minutes! += timed;
      continue;
    }

    const day = dayOf(e);
    const copy = copies.get(e.userBookId);
    let listened = 0;
    if (e.format === "audiobook") {
      if (copy?.seconds) listened = (delta / 100) * copy.seconds;
      day.seconds += listened;
      day.listenedPages += (delta / 100) * (copy?.pages || DEFAULT_BOOK_PAGES);
    } else if (copy?.pages) {
      day.pages += (delta / 100) * copy.pages;
    }
    day.percent += delta;
    day.minutes! += timed ?? listened / 60;
  }

  for (const day of days.values()) {
    day.pages = Math.round(day.pages);
    day.seconds = Math.round(day.seconds);
    day.listenedPages = Math.round(day.listenedPages);
    day.percent = Math.round(day.percent * 100) / 100;
    day.minutes = Math.round(day.minutes ?? 0);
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
 * One number per day for the rings, the week chart and the heatmap: pages read plus pages
 * listened (see DayActivity.listenedPages), falling back to percent points when neither is known.
 */
export function dayEffort(day: DayActivity | undefined): number {
  if (!day) return 0;
  const effort = day.pages + (day.listenedPages ?? 0);
  return effort > 0 ? effort : day.percent;
}

/** True when anything was read or listened to that day, a timed sitting that didn't move the place included. */
export function readOnDay(day: DayActivity | undefined): boolean {
  return dayEffort(day) > 0 || (day?.minutes ?? 0) > 0;
}

/** What a day's bar is labelled with: "412", "1.2k", "45m" or "5%". */
export function shortAmount(day: DayActivity): string {
  if (day.pages > 0) return day.pages >= 1000 ? `${(day.pages / 1000).toFixed(1).replace(/\.0$/, "")}k` : String(day.pages);
  if (day.seconds > 0) return formatHours(day.seconds);
  if (day.percent > 0) return `${Math.max(1, amountPercent(day.percent))}%`;
  return (day.minutes ?? 0) > 0 ? formatHours((day.minutes ?? 0) * 60) : "";
}

export function effortLevel(effort: number): 0 | 1 | 2 | 3 | 4 {
  if (effort <= 0) return 0;
  if (effort < 10) return 1;
  if (effort < 30) return 2;
  if (effort < 60) return 3;
  return 4;
}

/** How dark a day's square is: 0 for a day with nothing, and at least 1 for a timed sitting that didn't move the place. */
export function dayLevel(day: DayActivity | null | undefined): 0 | 1 | 2 | 3 | 4 {
  return day && readOnDay(day) ? (Math.max(1, effortLevel(dayEffort(day))) as 1 | 2 | 3 | 4) : 0;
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
      col.push({ date, day, level: dayLevel(day), future: date > today });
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
  /** A single comic issue: its pages count, but it isn't a book toward the goal. */
  isIssue?: boolean;
}

export interface PeriodTotals {
  pages: number;
  seconds: number;
  activeDays: number;
  /** Time read and listened, in minutes (see DayActivity.minutes). */
  minutes: number;
}

export function totalsBetween(days: ReadonlyMap<string, DayActivity>, from: string, to: string): PeriodTotals {
  const t = { pages: 0, seconds: 0, activeDays: 0, minutes: 0 };
  for (const day of days.values()) {
    if (day.date < from || day.date > to) continue;
    t.pages += day.pages;
    t.seconds += day.seconds;
    t.minutes += day.minutes ?? 0;
    t.activeDays++;
  }
  return t;
}

export interface YearSummary extends PeriodTotals {
  year: number;
  booksFinished: number;
  /** Single comic issues read, counted apart from books. */
  issuesFinished: number;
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
    issuesFinished: 0,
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
    if (s.isIssue) {
      summary.issuesFinished++;
      summary.finishedPages += s.pages ?? 0;
      continue;
    }
    summary.booksFinished++;
    summary.finishedByMonth[Number(s.finishedOn.slice(5, 7)) - 1]++;
    summary.finishedByFormat[s.format ?? "unknown"]++;
    if (s.format === "audiobook") summary.finishedSeconds += s.seconds ?? 0;
    else summary.finishedPages += s.pages ?? 0;
  }
  return summary;
}

/** "40 pages · 1h 5m" — what a day or period amounted to. */
export function describeAmount({ pages, seconds }: { pages: number; seconds: number }): string {
  const parts: string[] = [];
  if (pages > 0) parts.push(`${formatCount(pages)} ${pages === 1 ? "page" : "pages"}`);
  if (seconds > 0) parts.push(`${formatHours(seconds)} listened`);
  return parts.join(" · ") || "Nothing logged";
}


/** "12h", "3h 20m", "45m" — listening totals. */
export function formatHours(seconds: number): string {
  const m = Math.round(seconds / 60);
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  const rest = m % 60;
  return h >= 10 || rest === 0 ? `${h}h` : `${h}h ${rest}m`;
}

/** What a yearly goal counts: books finished, pages read (listening counts as the pages heard) or hours read and listened (DayActivity.minutes). */
export type GoalUnit = "books" | "pages" | "hours";
export const GOAL_UNITS: readonly GoalUnit[] = ["books", "pages", "hours"];
/** The most a goal can ask for (the database checks the same), and what the form suggests first. */
export const GOAL_LIMITS: Record<GoalUnit, { max: number; suggest: number }> = {
  books: { max: 1000, suggest: 12 },
  pages: { max: 500_000, suggest: 5000 },
  hours: { max: 5000, suggest: 100 },
};

export function isGoalUnit(value: unknown): value is GoalUnit {
  return value === "books" || value === "pages" || value === "hours";
}

/** "book" or "books", "page" or "pages", "hour" or "hours". */
export function goalUnitName(unit: GoalUnit, count: number): string {
  return count === 1 ? unit.slice(0, -1) : unit;
}

export interface GoalPace {
  target: number;
  finished: number;
  /** 0–100, for the progress ring. */
  percent: number;
  /** Books (or pages, or hours) ahead (+) or behind (-) of an even pace, rounded toward zero. */
  delta: number;
  status: "done" | "ahead" | "on_track" | "behind";
  /** How many a month are needed from here to hit the target (0 once done). */
  perMonthNeeded: number;
  /** Days left in the year after today. */
  daysLeft: number;
}

/** A yearly goal in its own unit, with how it is going. */
export interface YearGoal extends GoalPace {
  unit: GoalUnit;
}

function isLeap(year: number) {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

/**
 * How a yearly goal is going on `today` (YYYY-MM-DD, in the goal's year). A books goal is
 * ahead or behind from one book off an even pace; pages and hours allow 2% of the target,
 * so a page short doesn't read as behind.
 */
export function goalPace(target: number, finished: number, today: string, unit: GoalUnit = "books"): GoalPace {
  const year = Number(today.slice(0, 4));
  const dayOfYear = daysBetween(`${year}-01-01`, today) + 1;
  const daysInYear = isLeap(year) ? 366 : 365;
  const expected = (target * dayOfYear) / daysInYear;
  const raw = finished - expected;
  const delta = raw >= 0 ? Math.floor(raw) : Math.ceil(raw);
  const slack = unit === "books" ? 1 : Math.max(1, Math.round(target * 0.02));
  const monthsLeft = 12 - Number(today.slice(5, 7)) + 1 - (Number(today.slice(8, 10)) - 1) / 31;
  const remaining = Math.max(0, target - finished);
  const perMonth = remaining / Math.max(monthsLeft, 0.25);
  return {
    target,
    finished,
    // Rounded down, like reading progress: 999 of 1,000 pages is 99%, not 100%.
    percent: wholePercent((finished / target) * 100),
    delta,
    status: finished >= target ? "done" : delta >= slack ? "ahead" : delta <= -slack ? "behind" : "on_track",
    perMonthNeeded: remaining === 0 ? 0 : unit === "pages" ? Math.round(perMonth) : Math.round(perMonth * 10) / 10,
    daysLeft: daysInYear - dayOfYear,
  };
}

/** A goal of `target` in `unit` with `done` so far, on `today`. */
export function yearGoal(unit: GoalUnit, target: number, done: number, today: string): YearGoal {
  return { unit, ...goalPace(target, done, today, unit) };
}

/** A yearly goal as the reader set it: so many of a unit. */
export interface GoalChoice {
  unit: GoalUnit;
  target: number;
}

/** Next year's goal, which can be set ahead from December 1: the year, and the goal set for it so far. */
export interface UpcomingGoal {
  year: number;
  goal: GoalChoice | null;
}

/**
 * The year whose goal can be set ahead on `today` (YYYY-MM-DD): next year all through
 * December, when this year has too little left to plan for. Otherwise none.
 */
export function upcomingGoalYear(today: string): number | null {
  return today.slice(5, 7) === "12" ? Number(today.slice(0, 4)) + 1 : null;
}

/**
 * Which year's goal to show first where both can be set: this year's, or next year's when it
 * can be set and this year has none.
 */
export function goalYearFirst(year: number, goal: GoalChoice | null, upcoming: UpcomingGoal | null): number {
  return !goal && upcoming ? upcoming.year : year;
}

/**
 * The year Home asks for a goal for ("Fill your 2027 shelf", goal-shelf.ts), or null when it doesn't ask:
 * the coming year all through December and the new one in January, until it has a goal or the
 * reader closes the card for that year. Somebody with no book yet has Getting started first.
 * Worked out here for both apps: /api/v1/stats sends it as `goalPrompt`.
 */
export function goalPromptYear(
  today: string,
  reader: { goal: GoalChoice | null; upcoming: UpcomingGoal | null; hasBook: boolean; closedFor: number | null },
): number | null {
  if (!isGoalSeason(today) || !reader.hasBook) return null;
  const year = upcomingGoalYear(today) ?? Number(today.slice(0, 4));
  const goal = reader.upcoming?.year === year ? reader.upcoming.goal : reader.goal;
  // Closed for a later year too: the reader's day can differ between two devices at New Year.
  return goal || (reader.closedFor ?? 0) >= year ? null : year;
}

/** What Android's card says under its title, until it has the shelf (goal-shelf.ts) the website and the iPhone draw. */
export function goalPromptText(startsLater: boolean): string {
  return startsLater
    ? "Pick a number of books, pages or hours for the year. It starts January 1."
    : "Pick a number of books, pages or hours for the year, and we'll tell you if you're on pace.";
}

/** December and January, when readers set a goal for the new year. */
export function isGoalSeason(today: string): boolean {
  return ["12", "01"].includes(today.slice(5, 7));
}

/** "24 books", "5,000 pages", "1 hour". */
export function goalTargetText(goal: GoalChoice): string {
  return `${formatCount(goal.target)} ${goalUnitName(goal.unit, goal.target)}`;
}

/** "3 of 24 books", "1,200 of 5,000 pages", "1 of 100 hours". */
export function goalCount(goal: { unit?: GoalUnit; target: number; finished: number }): string {
  return `${formatCount(goal.finished)} of ${formatCount(goal.target)} ${goalUnitName(goal.unit ?? "books", goal.target)}`;
}

export function describeGoalPace(p: GoalPace & { unit?: GoalUnit }): string {
  const unit = p.unit ?? "books";
  switch (p.status) {
    case "done":
      return p.finished > p.target ? `Goal smashed, ${formatCount(p.finished - p.target)} over.` : "Goal reached!";
    case "ahead":
      return `${formatCount(p.delta)} ${goalUnitName(unit, p.delta)} ahead of schedule`;
    case "behind": {
      const left = p.target - p.finished;
      // In the last month "22 behind" and "13.5 a month" read oddly; say what's left instead.
      if (p.perMonthNeeded >= left) {
        const days = p.daysLeft === 0 ? "last day of the year" : `${p.daysLeft} ${p.daysLeft === 1 ? "day" : "days"} left`;
        return `${formatCount(left)} to go, ${days}.`;
      }
      return `${formatCount(-p.delta)} ${goalUnitName(unit, -p.delta)} behind pace. About ${p.perMonthNeeded.toLocaleString("en-US")} a month gets you there.`;
    }
    default:
      return "Right on track";
  }
}

// ---------------------------------------------------------------------------
// Time left and finish estimates
// ---------------------------------------------------------------------------

export interface FinishEstimate {
  /** "136 pages left", "3h 20m left" or "46% to go". */
  remaining: string;
  /** Percent of the book per day at the reader's recent pace, or null without enough history. */
  percentPerDay: number | null;
  daysLeft: number | null;
  /** YYYY-MM-DD, in the reader's zone. */
  finishDate: string | null;
}

const PACE_WINDOW_DAYS = 30;

/**
 * How much is left and, from the last month of entries for this book, when it'll be done.
 * Pace counts calendar days up to today, so a stalled book slows its own estimate.
 */
export function estimateFinish(
  bookEvents: readonly { percent: number; createdAt: string }[],
  current: { percent: number; format: ReadingFormat | null; pages: number | null; seconds: number | null; startedOn?: string | null },
  today: string,
  timeZone: string,
): FinishEstimate {
  const left = Math.max(0, 100 - current.percent);
  let remaining: string;
  if (left === 0) remaining = "Finished";
  else if (current.format === "audiobook" && current.seconds) remaining = `${formatHours((left / 100) * current.seconds)} left`;
  else if (current.format !== "audiobook" && current.pages) {
    const pages = Math.max(1, Math.round((left / 100) * current.pages));
    remaining = `${formatCount(pages)} ${pages === 1 ? "page" : "pages"} left`;
  } else remaining = `${100 - wholePercent(current.percent)}% to go`;

  const none = { remaining, percentPerDay: null, daysLeft: null, finishDate: null };
  if (left === 0) return none;

  // Sort by the instant, not the day: callers pass newest-first or oldest-first lists,
  // and within one day the last entry has to win.
  const sorted = [...bookEvents]
    .sort((a, b) => Date.parse(a.createdAt) - Date.parse(b.createdAt))
    .map((e) => ({ percent: e.percent, date: dayKey(e.createdAt, timeZone) }));
  const windowStart = addDays(today, -PACE_WINDOW_DAYS);
  const before = sorted.filter((e) => e.date < windowStart).at(-1);
  const inWindow = sorted.filter((e) => e.date >= windowStart);
  const latest = inWindow.at(-1);
  if (!latest) return none;

  // With no older entry, a recent start date counts as 0% on that day.
  const started = !before && current.startedOn && current.startedOn >= windowStart && current.startedOn < inWindow[0].date;
  const base = before ?? (started ? { percent: 0, date: current.startedOn! } : inWindow[0]);
  const startDate = before ? windowStart : base.date;
  const gain = latest.percent - base.percent;
  const span = Math.max(1, daysBetween(startDate, today));
  if (gain <= 0 || (!before && !started && inWindow.length < 2)) return none;

  const percentPerDay = gain / span;
  const daysLeft = Math.ceil(left / percentPerDay);
  if (daysLeft > 365) return { ...none, percentPerDay };
  return { remaining, percentPerDay, daysLeft, finishDate: addDays(today, daysLeft) };
}

/** Where the reader will be on `date` at their pace (for "by the meeting you'll be at 78%"). */
export function projectedPercent(estimate: FinishEstimate, currentPercent: number, today: string, date: string): number | null {
  if (estimate.percentPerDay == null) return null;
  return Math.min(100, Math.round(currentPercent + estimate.percentPerDay * Math.max(0, daysBetween(today, date))));
}

/** "Done by Sat, Dec 13", "Could finish tomorrow", or null when there's no estimate. */
export function describeFinish(estimate: FinishEstimate, today: string): string | null {
  if (estimate.daysLeft == null || !estimate.finishDate) return null;
  if (estimate.daysLeft <= 0 || estimate.finishDate === today) return "Could finish today";
  if (estimate.daysLeft === 1) return "Could finish tomorrow";
  const label = formatDay(estimate.finishDate, {
    weekday: estimate.daysLeft < 7 ? "long" : "short",
    ...(estimate.daysLeft < 7 ? {} : { month: "short", day: "numeric" }),
  });
  return `Done by ${label} at your pace`;
}

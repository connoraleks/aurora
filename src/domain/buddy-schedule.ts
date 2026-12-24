/**
 * A buddy read's dates and weekly schedule: "Split it into weeks" turns a start and finish
 * date into weeks that each cover a stretch of the book, by chapter when the book has a
 * chapter list, else by page, else by percent. The database stores the weeks and sends each
 * week's reminder (set_buddy_read_schedule, queue_buddy_read_reminders). Mirrored on iPhone
 * in ios/Aurora/Domain/BuddySchedule.swift; the tests in both use the same cases.
 */
import { chapterKey } from "./chapters";
import { percentText } from "./progress";

export const MAX_WEEKS = 52;
export const LABEL_MAX = 80;

export interface BuddyWeek {
  /** "Chapters 1–6", "Pages 1–84", "To 25%". */
  label: string;
  /** Where readers should be when the week ends, as a percent of the book. */
  to_percent: number;
  /** Date-only, YYYY-MM-DD. */
  starts_on: string;
  ends_on: string;
}

export interface ScheduleChapter {
  title: string;
  /** Where the chapter ends, as a percent of the book. */
  endPercent: number;
}

const DAY = 86_400_000;
const parse = (d: string) => Date.parse(`${d}T00:00:00Z`);
const iso = (ms: number) => new Date(ms).toISOString().slice(0, 10);
export const addDays = (d: string, days: number) => iso(parse(d) + days * DAY);
/** Whole days from a to b (b - a). */
export const daysBetween = (a: string, b: string) => Math.round((parse(b) - parse(a)) / DAY);

/** How many weeks a start and finish date make: a week per started 7 days, 1 to 52. */
export function weekCount(startsOn: string, endsOn: string): number {
  const days = daysBetween(startsOn, endsOn) + 1;
  if (!Number.isFinite(days) || days < 1) return 0;
  return Math.min(MAX_WEEKS, Math.ceil(days / 7));
}

const clip = (label: string) => (label.length <= LABEL_MAX ? label : `${label.slice(0, LABEL_MAX - 1).trimEnd()}…`);

/** "Chapter 4", "Chapters 1–6", or "Prologue – Chapter 3" when the titles aren't numbered. */
export function chapterRangeLabel(first: string, last: string): string {
  const a = chapterKey(first);
  const b = chapterKey(last);
  if (a.startsWith("ch:") && b.startsWith("ch:")) {
    return a === b ? `Chapter ${a.slice(3)}` : `Chapters ${a.slice(3)}–${b.slice(3)}`;
  }
  return clip(first === last ? first.trim() : `${first.trim()} – ${last.trim()}`);
}

/** For each week, the index of the last chapter it covers: as even as the chapters allow. */
function chapterBreaks(chapters: ScheduleChapter[], weeks: number): number[] {
  const breaks: number[] = [];
  let prev = -1;
  for (let w = 0; w < weeks; w++) {
    if (w === weeks - 1) {
      breaks.push(chapters.length - 1);
      break;
    }
    const target = ((w + 1) / weeks) * 100;
    // Leave at least one chapter for each week still to come.
    const last = chapters.length - (weeks - w);
    let best = prev + 1;
    for (let i = prev + 1; i <= last; i++) {
      if (Math.abs(chapters[i].endPercent - target) < Math.abs(chapters[best].endPercent - target)) best = i;
    }
    breaks.push(best);
    prev = best;
  }
  return breaks;
}

const round2 = (n: number) => Math.round(n * 100) / 100;

/**
 * Split the book across the weeks between two dates. Chapters win when there are at least
 * as many as weeks; then pages when the page count is known; else even percents.
 */
export function splitIntoWeeks(opts: { startsOn: string; endsOn: string; chapters?: ScheduleChapter[]; pageCount?: number | null }): BuddyWeek[] {
  const n = weekCount(opts.startsOn, opts.endsOn);
  if (n === 0) return [];
  const dates = Array.from({ length: n }, (_, i) => ({
    starts_on: addDays(opts.startsOn, i * 7),
    ends_on: i === n - 1 ? opts.endsOn : addDays(opts.startsOn, i * 7 + 6),
  }));
  const chapters = opts.chapters ?? [];
  if (chapters.length >= n) {
    const breaks = chapterBreaks(chapters, n);
    return breaks.map((end, i) => {
      const start = i === 0 ? 0 : breaks[i - 1] + 1;
      return {
        label: chapterRangeLabel(chapters[start].title, chapters[end].title),
        to_percent: i === n - 1 ? 100 : round2(Math.min(100, Math.max(0, chapters[end].endPercent))),
        ...dates[i],
      };
    });
  }
  const pages = opts.pageCount && opts.pageCount >= n ? opts.pageCount : null;
  let fromPage = 1;
  return dates.map((d, i) => {
    const pct = i === n - 1 ? 100 : round2(((i + 1) / n) * 100);
    if (pages) {
      const toPage = i === n - 1 ? pages : Math.max(fromPage, Math.round((pct / 100) * pages));
      const label = fromPage === toPage ? `Page ${toPage}` : `Pages ${fromPage}–${toPage}`;
      fromPage = toPage + 1;
      return { label, to_percent: pct, ...d };
    }
    return { label: i === n - 1 ? "To the end" : `To ${percentText(pct)}`, to_percent: pct, ...d };
  });
}

/** The week that holds `today` (YYYY-MM-DD), or null before the first and after the last. */
export function currentWeekIndex(weeks: Pick<BuddyWeek, "starts_on" | "ends_on">[], today: string): number | null {
  const i = weeks.findIndex((w) => w.starts_on <= today && today <= w.ends_on);
  return i < 0 ? null : i;
}

/** "Jan 5", in UTC like every date-only value. */
export function shortDate(d: string): string {
  return new Date(parse(d)).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
}

/** "Jan 5 – Feb 1", "From Jan 5", "Finish by Feb 1", or null without dates. */
export function datesLine(startsOn: string | null, endsOn: string | null): string | null {
  if (startsOn && endsOn) return `${shortDate(startsOn)} – ${shortDate(endsOn)}`;
  if (startsOn) return `From ${shortDate(startsOn)}`;
  if (endsOn) return `Finish by ${shortDate(endsOn)}`;
  return null;
}

/** Under a week: where the viewer stands against it. */
export function weekStatus(week: Pick<BuddyWeek, "to_percent" | "starts_on" | "ends_on">, myPercent: number | null, today: string): "done" | "now" | "behind" | "later" {
  if (myPercent != null && myPercent >= week.to_percent) return "done";
  if (today > week.ends_on) return "behind";
  if (today >= week.starts_on) return "now";
  return "later";
}

/** Today as YYYY-MM-DD in the reader's own time zone (the web passes the browser's). */
export function localToday(now = new Date()): string {
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, "0");
  const d = String(now.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

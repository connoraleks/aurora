import { daysBetween, formatDay } from "./days";
import { formatDuration, type ReadingFormat, wholePercent } from "./progress";
import { counted, firstName, formatCount, listed } from "./words";

/**
 * How fast a book was read, in the two ways the app says it.
 *
 * Days to finish compare people: first day to last day, the same for every format, and only on
 * the same book. Pages an hour are the reader's own, from measured or timed time, or an estimate
 * from an Audible screenshot's speed. Who is ranked, and what was measured, the database decides
 * (supabase/migrations/20270409000100_finish_times.sql). This is the wording, the same as
 * ios/Aurora/Domain/FinishTimes.swift; change both together.
 */

/** A row of finish_times: someone who finished the book (place, days) or is reading it (day). */
export interface FinishTime {
  user_id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  format: ReadingFormat | null;
  place: number | null;
  days: number | null;
  day: number | null;
  progress_percent: number | null;
}

/** A row of my_reading_speeds: one of your books, by eye or by ear. */
export interface BookSpeed {
  book_id: string;
  title: string;
  cover_url: string | null;
  listening: boolean;
  pages: number;
  seconds: number;
  speed: number | null;
  estimated: boolean;
}

/** A row of my_quickest_reads. */
export interface QuickRead {
  book_id: string;
  title: string;
  cover_url: string | null;
  pages: number;
  days: number;
}

export const FINISH_TIMES_NOTE = "First day to last day, the same for every format.";
export const CLUB_FINISH_NOTE = "Shown once the club has met. Each person's clock starts on their own first day.";
export const QUICKEST_NOTE = "Ranked by pages a day, so long and short books compare fairly.";
/** How many books each list on Stats shows. */
export const SPEED_BOOKS = 5;

const FORMAT: Record<ReadingFormat, string> = { physical: "On paper", ebook: "Ebook", audiobook: "Audiobook" };

/** "9 days". */
export const daysText = (days: number): string => counted(days, "day");

/** What stands under a name: how they read it. */
export const formatText = (format: ReadingFormat | null): string | null => (format ? FORMAT[format] : null);

// The book's page --------------------------------------------------------------------------------

/** "Day 5, on course for 9 days" while you read it. `finishOn` is the day you'd finish at your pace. */
export function courseLine(startedOn: string | null, finishOn: string | null, today: string): string | null {
  if (!startedOn) return null;
  const day = daysBetween(startedOn, today) + 1;
  // Months in, the count stops being useful, and says so unkindly.
  if (day < 1 || day > 90) return null;
  const total = finishOn ? daysBetween(startedOn, finishOn) + 1 : null;
  return total != null && total >= day && total <= 365 ? `Day ${day}, on course for ${daysText(total)}` : `Day ${day}`;
}

/** "Priya finished it in 7 days": the quickest of the others, to read toward. */
export function paceNote(times: readonly FinishTime[], viewerId: string | null): { text: string; who: FinishTime } | null {
  const done = times.filter((t) => t.days != null && t.user_id !== viewerId);
  if (done.length === 0) return null;
  const who = done.reduce((a, b) => (b.days! < a.days! ? b : a));
  const days = who.days === 1 ? "a day" : daysText(who.days!);
  return { who, text: done.length === 1 ? `${firstName(who.display_name)} finished it in ${days}` : `Quickest so far: ${firstName(who.display_name)}, in ${days}` };
}

/**
 * A finished book's heading and the line under it: "Read in 9 days" over "Dec 20 to Dec 28 ·
 * 7 sittings". Without a start date it says when it was finished. `today` picks when a year shows.
 */
export function finishedLines(startedOn: string | null, finishedOn: string | null, eventDays: readonly string[], today: string): { title: string; detail: string | null } {
  const short = (day: string) =>
    formatDay(day, { month: "short", day: "numeric", ...(day.slice(0, 4) === today.slice(0, 4) ? {} : { year: "numeric" }) });
  const sittings = new Set(eventDays).size;
  const sat = sittings > 1 ? `${sittings} sittings` : null;
  if (!finishedOn) return { title: "Finished", detail: sat };
  const days = startedOn ? daysBetween(startedOn, finishedOn) + 1 : 0;
  if (!startedOn || !(days >= 1 && days < 3650)) return { title: `Finished ${short(finishedOn)}`, detail: sat };
  // Both in another year: once is enough.
  const from = startedOn.slice(0, 4) === finishedOn.slice(0, 4) ? formatDay(startedOn, { month: "short", day: "numeric" }) : short(startedOn);
  const dates = days === 1 ? short(finishedOn) : `${from} to ${short(finishedOn)}`;
  return { title: days === 1 ? "Read in a day" : `Read in ${daysText(days)}`, detail: [dates, sat].filter(Boolean).join(" · ") };
}

/** Those still reading, under the ranking: "is on day 4, at 71%". */
export const readingLine = (t: Pick<FinishTime, "day" | "progress_percent">): string => `is on day ${t.day ?? 1}, at ${wholePercent(t.progress_percent ?? 0)}%`;

/** A club's heading: "Fastest finish: you", "Fastest finish: Ana and Priya" for a tie. Null with fewer than two. */
export function fastestFinish(times: readonly FinishTime[], viewerId: string | null): { title: string; detail: string } | null {
  const done = times.filter((t) => t.days != null);
  if (done.length < 2) return null;
  const first = done.filter((t) => t.place === 1);
  const names = first.map((t) => (t.user_id === viewerId ? "you" : firstName(t.display_name))).sort((a, b) => Number(b === "you") - Number(a === "you"));
  const how = first.length === 1 ? formatText(first[0].format) : null;
  return {
    title: names.length > 3 ? `Fastest finish: a tie of ${names.length}` : `Fastest finish: ${listed(names)}`,
    detail: [daysText(first[0].days!), how && how.toLowerCase()].filter(Boolean).join(", "),
  };
}

// Your speed -------------------------------------------------------------------------------------

/** Pages an hour, whole. */
export const pagesAnHour = (s: Pick<BookSpeed, "pages" | "seconds">): number => Math.round(s.pages / (s.seconds / 3600));

/** "2×", "1.25×": to the nearest 0.05, the steps players offer. */
export const speedText = (speed: number): string => `${Number((Math.round(speed * 20) / 20).toFixed(2))}×`;

/** "about 62" for an estimate, else "43". */
export const speedValue = (s: Pick<BookSpeed, "pages" | "seconds" | "estimated">): string => `${s.estimated ? "about " : ""}${formatCount(pagesAnHour(s))}`;

/** "357 pages in 7h 0m", or where an estimate comes from. */
export const speedDetail = (s: BookSpeed): string =>
  s.estimated
    ? `Estimate, from ${speedText(s.speed ?? 1)} in your last screenshot`
    : `${counted(Math.max(1, Math.round(s.pages)), "page")} in ${formatDuration(s.seconds)}${s.listening && s.speed ? `, at ${speedText(s.speed)}` : ""}`;

/** What the number counts: "pages an hour", or "pages an hour, listening at 2×". */
export const speedLabel = (s: Pick<BookSpeed, "listening" | "speed">): string =>
  s.listening ? `pages an hour, listening${s.speed ? ` at ${speedText(s.speed)}` : ""}` : "pages an hour, reading";

/**
 * Your speed over all your books, by eye and by ear. By ear, measured time wins; with none, it's
 * the estimate from your latest screenshot (rows come latest first).
 */
export function overallSpeeds(rows: readonly BookSpeed[]): { reading: BookSpeed | null; listening: BookSpeed | null } {
  const sum = (list: BookSpeed[]): BookSpeed | null => {
    if (list.length === 0) return null;
    const seconds = list.reduce((n, r) => n + r.seconds, 0);
    const known = list.filter((r) => r.speed != null);
    const heard = known.reduce((n, r) => n + r.seconds, 0);
    return {
      ...list[0],
      pages: list.reduce((n, r) => n + r.pages, 0),
      seconds,
      speed: heard > 0 ? known.reduce((n, r) => n + r.speed! * r.seconds, 0) / heard : null,
    };
  };
  const heard = rows.filter((r) => r.listening);
  return {
    reading: sum(rows.filter((r) => !r.listening)),
    listening: sum(heard.filter((r) => !r.estimated)) ?? heard[0] ?? null,
  };
}

/** "89 a day". */
export const pagesADay = (r: Pick<QuickRead, "pages" | "days">): string => `${formatCount(Math.max(1, r.pages / r.days))} a day`;

/** "357 pages in 4 days". */
export const quickDetail = (r: Pick<QuickRead, "pages" | "days">): string => `${counted(r.pages, "page")} in ${daysText(r.days)}`;

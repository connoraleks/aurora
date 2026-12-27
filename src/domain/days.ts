/**
 * Calendar days, written YYYY-MM-DD as the database keeps them: which day an instant falls on,
 * counting between days, and how a day is shown. A day has no time zone, so it's always read
 * and shown in UTC; read any other way, "2026-12-24" shows as the 23rd west of London.
 */

export const DAY_MS = 86_400_000;

const start = (day: string) => Date.parse(`${day.slice(0, 10)}T00:00:00Z`);

// Keyed by the zone's canonical name only, and capped: the zone comes from the request.
const dayFormatters = new Map<string, Intl.DateTimeFormat>();
const MAX_DAY_FORMATTERS = 64;

/** The calendar date (YYYY-MM-DD) of an instant in a time zone. */
export function dayKey(instant: string | number | Date, timeZone: string): string {
  let fmt = dayFormatters.get(timeZone);
  if (!fmt) {
    fmt = new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" });
    const canonical = fmt.resolvedOptions().timeZone;
    const known = dayFormatters.get(canonical);
    if (known) {
      fmt = known;
    } else if (canonical === timeZone) {
      if (dayFormatters.size >= MAX_DAY_FORMATTERS) dayFormatters.clear();
      dayFormatters.set(canonical, fmt);
    }
  }
  return fmt.format(typeof instant === "string" ? new Date(instant) : instant);
}

/** Today in this browser's own time zone. The server uses `dayKey` with the reader's. */
export function localToday(now = new Date()): string {
  const two = (n: number) => String(n).padStart(2, "0");
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
}

/** Add days to a YYYY-MM-DD date. */
export const addDays = (day: string, days: number): string => new Date(start(day) + days * DAY_MS).toISOString().slice(0, 10);

/** Whole days from a to b (b - a). */
export const daysBetween = (a: string, b: string): number => Math.round((start(b) - start(a)) / DAY_MS);

/** 0 = Monday … 6 = Sunday. */
export const weekday = (day: string): number => (new Date(start(day)).getUTCDay() + 6) % 7;

/** A day in words, in whatever parts are asked for: `{ month: "long", day: "numeric" }` gives "December 24". */
export const formatDay = (day: string, parts: Intl.DateTimeFormatOptions): string =>
  new Date(start(day)).toLocaleDateString("en-US", { ...parts, timeZone: "UTC" });

/** "Dec 24" */
export const shortDay = (day: string): string => formatDay(day, { month: "short", day: "numeric" });

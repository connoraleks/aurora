/**
 * The reading timer: time a sitting with any book (paper, Kindle, Audible), then log where you
 * got to with the minutes attached. One timer per reader, kept on the account
 * (`reading_timers`), so it runs on the website and the iPhone at once. Shared wording and math
 * with ios/Aurora/Domain/ReadingTimer.swift (a test keeps them in step).
 */

export interface ReadingTimer {
  userBookId: string;
  /** ISO instant. */
  startedAt: string;
  /** ISO instant while paused, else null. */
  pausedAt: string | null;
  /** Seconds spent paused before the current run. */
  pausedSeconds: number;
}

/** A log holds at most a day of minutes (the database checks the same). */
export const TIMER_MAX_MINUTES = 1440;

export interface TimerRow {
  user_book_id: string;
  started_at: string;
  paused_at: string | null;
  paused_seconds: number;
}

export function timerFromRow(row: TimerRow | null | undefined): ReadingTimer | null {
  if (!row) return null;
  return { userBookId: row.user_book_id, startedAt: row.started_at, pausedAt: row.paused_at, pausedSeconds: row.paused_seconds ?? 0 };
}

/** Seconds timed so far: from the start to now (or to the pause), less the time paused. */
export function timerElapsedSeconds(timer: ReadingTimer, now: Date | number = Date.now()): number {
  const end = timer.pausedAt ? Date.parse(timer.pausedAt) : typeof now === "number" ? now : now.getTime();
  return Math.max(0, Math.floor((end - Date.parse(timer.startedAt)) / 1000) - timer.pausedSeconds);
}

/**
 * The minutes a timed sitting adds to its log: rounded to the nearest minute, at most a day.
 * Under half a minute is no time at all (null), so a timer started by mistake adds nothing.
 */
export function timerMinutes(elapsedSeconds: number): number | null {
  const minutes = Math.round(elapsedSeconds / 60);
  return minutes >= 1 ? Math.min(TIMER_MAX_MINUTES, minutes) : null;
}

/**
 * Longer than this in one sitting and the timer was probably left running (overnight, say), so
 * the log form asks for the time read instead of filling it in.
 */
export const TIMER_LONG_MINUTES = 240;

/**
 * What the log form fills in for a timed sitting, and what it says about it. A timer that ran
 * past TIMER_LONG_MINUTES leaves the field empty, so a forgotten one never adds hours nobody read.
 */
export function timerLogFill(timedMinutes: number | null): { minutes: number | null; note: string } {
  if (timedMinutes == null || timedMinutes <= TIMER_LONG_MINUTES) {
    return { minutes: timedMinutes, note: "Saving ends the timer. Change the time if you stepped away." };
  }
  const ran = timedMinutes >= TIMER_MAX_MINUTES ? "a day or more" : minutesText(timedMinutes);
  return {
    minutes: null,
    note: `Your timer ran for ${ran}, so it may have been left on. Enter the minutes you read, or leave it empty. Saving ends the timer.`,
  };
}

/** The running clock: "4:07", "12:30", "1:02:03". */
export function timerClock(elapsedSeconds: number): string {
  const s = Math.max(0, Math.floor(elapsedSeconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = String(s % 60).padStart(2, "0");
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${sec}` : `${m}:${sec}`;
}

/** What a log's time says on the book page and in the log form: "25 min", "1 hr 5 min". */
export function minutesText(minutes: number): string {
  const m = Math.max(0, Math.round(minutes));
  if (m < 60) return `${m} min`;
  const h = Math.floor(m / 60);
  const rest = m % 60;
  return rest === 0 ? `${h} hr` : `${h} hr ${rest} min`;
}

/** Parses a typed time read: "25", "25m", "1:05" (h:mm), "1h 5m". Null when it isn't one. */
export function parseMinutes(text: string): number | null {
  const t = text.trim().toLowerCase();
  if (!t) return null;
  let minutes: number | null = null;
  if (/^\d{1,4}$/.test(t)) minutes = Number(t);
  else if (/^\d{1,4}\s*(m|min|mins|minutes?)$/.test(t)) minutes = Number.parseInt(t, 10);
  else if (/^\d{1,2}:\d{2}$/.test(t)) {
    const [h, m] = t.split(":").map(Number);
    minutes = m < 60 ? h * 60 + m : null;
  } else {
    const match = /^(\d{1,2})\s*h(?:rs?|ours?)?\s*(?:(\d{1,2})\s*(?:m|min|mins|minutes?)?)?$/.exec(t);
    if (match) minutes = Number(match[1]) * 60 + (match[2] ? Number(match[2]) : 0);
  }
  return minutes != null && minutes >= 1 && minutes <= TIMER_MAX_MINUTES ? minutes : null;
}

/** Words for the timer bar, shared with the iPhone app. */
export const TIMER_WORDS = {
  start: "Start timer",
  pause: "Pause",
  resume: "Resume",
  stop: "Stop and log",
  discard: "Discard",
  paused: "Paused",
  timeRead: "Time read",
} as const;

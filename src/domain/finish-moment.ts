/**
 * The finish moment: what plays when you finish a book today. A quiet "Finished" stamp with
 * the date pressed onto the page, the stamp with confetti falling behind it, or nothing.
 * Chosen in Settings → Appearance and saved on the account (user_settings.finish_moment), so
 * the website and the iPhone app match. It plays for finishing today ("I finished it", logging
 * to the end, the last page in the iPhone reader), not for shelving a book read before, and
 * not for a single comic issue. The iPhone app mirrors this file
 * (ios/Aurora/Domain/FinishMoment.swift).
 */

export const FINISH_MOMENTS = ["stamp", "confetti", "none"] as const;
export type FinishMoment = (typeof FINISH_MOMENTS)[number];

export const DEFAULT_FINISH_MOMENT: FinishMoment = "stamp";

export const FINISH_MOMENT_LABELS: Record<FinishMoment, string> = {
  stamp: "A quiet stamp",
  confetti: "Confetti",
  none: "Nothing",
};

export const FINISH_MOMENT_HINTS: Record<FinishMoment, string> = {
  stamp: "A Finished stamp with the date presses onto the page for a moment.",
  confetti: "The Finished stamp, with confetti falling behind it.",
  none: "The book moves to Read, and that's all.",
};

/** Under the choice in Settings → Appearance. */
export const FINISH_MOMENT_SCOPE =
  "Plays when you finish a book today. Saved to your account, so the website and the iPhone app match.";

/** How long each one is on screen, in milliseconds. */
export const FINISH_MOMENT_MS: Record<FinishMoment, number> = { stamp: 2200, confetti: 3000, none: 0 };

export const CONFETTI_COUNT = 36;

/** A stored value, or the stamp when it's missing or one this app doesn't know. */
export function parseFinishMoment(value: unknown): FinishMoment {
  return FINISH_MOMENTS.includes(value as FinishMoment) ? (value as FinishMoment) : DEFAULT_FINISH_MOMENT;
}

/** Whether two YYYY-MM-DD days are the same day or next to each other. */
function withinADay(a: string, b: string): boolean {
  const at = Date.parse(`${a}T00:00:00Z`);
  const bt = Date.parse(`${b}T00:00:00Z`);
  return Number.isFinite(at) && Number.isFinite(bt) && Math.abs(at - bt) <= 86_400_000;
}

/**
 * Whether the moment plays for a change to a copy on screen: it wasn't finished, now it is,
 * the finish date is today, and it isn't a single comic issue. A book read before and shelved
 * now has an earlier date or none. The day before and after count as today, because the
 * database dates a finish in UTC and `today` is the reader's own day.
 */
export function playsFinishMoment(change: {
  style: FinishMoment;
  was: string | null;
  now: string | null;
  finishedOn: string | null;
  today: string;
  issue: boolean;
}): boolean {
  if (change.style === "none" || change.issue) return false;
  if (change.was === null || change.was === "finished" || change.now !== "finished") return false;
  return change.finishedOn !== null && withinADay(change.finishedOn, change.today);
}

const MONTHS = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];

/** The date on the stamp, from a YYYY-MM-DD day: "DEC 17, 2026". "" for anything else. */
export function stampDate(day: string): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(day);
  if (!match) return "";
  const month = MONTHS[Number(match[2]) - 1];
  const date = Number(match[3]);
  if (!month || date < 1 || date > 31) return "";
  return `${month} ${date}, ${match[1]}`;
}

/** One piece of confetti: where it starts, when, how far it drifts and turns, and its color (0 to 3). */
export interface ConfettiPiece {
  /** Start, in percent of the width. */
  left: number;
  delayMs: number;
  durationMs: number;
  /** Sideways drift over the fall, in px (either way). */
  drift: number;
  /** Turns over the fall, in degrees. */
  turn: number;
  /** Width in px; pieces are a little taller than wide. */
  size: number;
  tone: number;
}

/** The same confetti every time (no dice): spread across the width, falling for 1.6 to 2.4 seconds. */
export function confettiPieces(count = CONFETTI_COUNT): ConfettiPiece[] {
  // A small fixed sequence (Park and Miller's generator, whose products stay exact in a
  // JavaScript number), so the website and the iPhone app draw the same shower.
  let seed = 20261217;
  const next = () => {
    seed = (seed * 48271) % 2147483647;
    return seed / 2147483647;
  };
  return Array.from({ length: count }, (_, i) => ({
    left: Math.round(((i + next()) / count) * 1000) / 10,
    delayMs: Math.round(next() * 500),
    durationMs: 1600 + Math.round(next() * 800),
    drift: Math.round((next() - 0.5) * 160),
    turn: Math.round((next() - 0.5) * 1080),
    size: 6 + Math.round(next() * 4),
    tone: i % 4,
  }));
}

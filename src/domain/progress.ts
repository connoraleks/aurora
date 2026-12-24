/**
 * Reading progress in any format, normalised to a percent of the book.
 * Pure TypeScript with no framework imports, so the web app, server code and
 * (later) a native app's JS layer can share it.
 */

export type ReadingFormat = "physical" | "ebook" | "audiobook";

export type ProgressInput =
  | { kind: "percent"; percent: number }
  | { kind: "page"; page: number; totalPages: number }
  | { kind: "time"; positionSeconds: number; totalSeconds: number };

/** Round to two decimals and clamp to 0–100, matching numeric(5,2) in the database. */
export function clampPercent(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.round(Math.min(100, Math.max(0, value)) * 100) / 100;
}

/**
 * How a percent is rounded for showing. Three kinds, and every screen uses these so they
 * agree with each other and with the iPhone app (ios/Shared/Percent.swift):
 *
 *  - a place in a book (how far someone is) rounds DOWN, so 99.6% never reads as 100%;
 *  - a place something waits at ("opens when you reach 43%") rounds UP, so by the time a
 *    reader's own number says 43% it has opened;
 *  - an amount (a club's average, how much of a book was read in a day) rounds to the
 *    nearest whole.
 */
export function wholePercent(place: number): number {
  if (!Number.isFinite(place)) return 0;
  return Math.floor(Math.min(100, Math.max(0, place)));
}

/** "42%" for a place in a book. */
export function percentText(place: number): string {
  return `${wholePercent(place)}%`;
}

/** The whole percent to name for something that opens once a reader reaches a place. */
export function reachPercent(place: number): number {
  if (!Number.isFinite(place)) return 0;
  return Math.ceil(Math.min(100, Math.max(0, place)));
}

/** The whole percent for an amount, not a place: nearest, and never below zero. */
export function amountPercent(amount: number): number {
  if (!Number.isFinite(amount)) return 0;
  return Math.round(Math.max(0, amount));
}

export function toPercent(input: ProgressInput): number {
  switch (input.kind) {
    case "percent":
      return clampPercent(input.percent);
    case "page":
      if (input.totalPages <= 0) throw new RangeError("totalPages must be positive");
      return clampPercent((input.page / input.totalPages) * 100);
    case "time":
      if (input.totalSeconds <= 0) throw new RangeError("totalSeconds must be positive");
      return clampPercent((input.positionSeconds / input.totalSeconds) * 100);
  }
}

/**
 * Audiobook positions into seconds: "1:02:03" (h:mm:ss), "4:30" (h:mm, since books run
 * for hours), "3h 20m", "3h" or "45m".
 */
export function parseDuration(text: string): number | null {
  const trimmed = text.trim().toLowerCase();
  const hm = /^(?:(\d+)\s*h)?\s*(?:(\d+)\s*m)?$/.exec(trimmed);
  if (hm && (hm[1] || hm[2])) return Number(hm[1] ?? 0) * 3600 + Number(hm[2] ?? 0) * 60;
  const parts = trimmed.split(":");
  if (parts.length < 2 || parts.length > 3 || parts.some((p) => !/^\d+$/.test(p))) return null;
  const nums = parts.map(Number);
  if (nums.slice(1).some((n) => n >= 60)) return null;
  const [h, m, sec = 0] = nums;
  return h * 3600 + m * 60 + sec;
}

export function formatDuration(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  return h > 0 ? `${h}h ${m}m` : `${m}m`;
}

export function describeProgress(format: ReadingFormat | null, percent: number): string {
  const p = clampPercent(percent);
  if (p >= 100) return "Finished";
  if (p === 0) return "Not started";
  const verb = format === "audiobook" ? "listened" : "read";
  return `${percentText(p)} ${verb}`;
}

/** "left" is audiobook time remaining, which players such as Audible show more readily than time listened. */
export type ProgressMode = "page" | "percent" | "time" | "left";

export interface ProgressEntry {
  percent: number;
  page: number | null;
  positionSeconds: number | null;
  /** Total to save on the shelf entry, so the next log needs only the position. */
  totalPages: number | null;
  totalSeconds: number | null;
}

/** The usual way to log each format. Ebooks can also log pages; audiobooks default to time left. */
export function defaultMode(format: ReadingFormat | null): ProgressMode {
  return format === "audiobook" ? "left" : format === "ebook" ? "percent" : "page";
}

/**
 * Turn what a reader typed ("page 136 of 272", "4:30 of 10:05", "42%") into a progress entry.
 * Returns an error message for the form instead of throwing.
 */
export function parseProgressEntry(
  mode: ProgressMode,
  position: string,
  total: string | null,
): ProgressEntry | { error: string } {
  const pos = position.trim();
  const tot = total?.trim() ?? "";
  switch (mode) {
    case "percent": {
      const n = Number(pos.replace(/%$/, ""));
      if (!pos || !Number.isFinite(n) || n < 0 || n > 100) return { error: "Enter a percent from 0 to 100." };
      return { percent: clampPercent(n), page: null, positionSeconds: null, totalPages: null, totalSeconds: null };
    }
    case "page": {
      const page = Number(pos);
      const totalPages = Number(tot);
      if (!/^\d+$/.test(pos)) return { error: "Enter the page you're on." };
      if (!/^\d+$/.test(tot) || totalPages <= 0 || totalPages > 50_000) return { error: "Enter how many pages your copy has." };
      if (page > totalPages) return { error: "That page is past the end of the book." };
      return {
        percent: toPercent({ kind: "page", page, totalPages }),
        page,
        positionSeconds: null,
        totalPages,
        totalSeconds: null,
      };
    }
    case "time": {
      const positionSeconds = parseDuration(pos);
      const totalSeconds = parseDuration(tot);
      if (positionSeconds == null) return { error: "Enter where you are, like 4:30 or 4h 30m." };
      if (!totalSeconds) return { error: "Enter the audiobook's length, like 10:05 or 10h 5m." };
      if (positionSeconds > totalSeconds) return { error: "That's past the end of the audiobook." };
      return {
        percent: toPercent({ kind: "time", positionSeconds, totalSeconds }),
        page: null,
        positionSeconds,
        totalPages: null,
        totalSeconds,
      };
    }
    case "left": {
      const leftSeconds = parseDuration(pos);
      const totalSeconds = parseDuration(tot);
      if (leftSeconds == null) return { error: "Enter the time left, like 6:12 or 6h 12m." };
      if (!totalSeconds) return { error: "Enter the audiobook's length, like 10:05 or 10h 5m." };
      if (leftSeconds > totalSeconds) return { error: "That's more time left than the whole audiobook." };
      const positionSeconds = totalSeconds - leftSeconds;
      return {
        percent: toPercent({ kind: "time", positionSeconds, totalSeconds }),
        page: null,
        positionSeconds,
        totalPages: null,
        totalSeconds,
      };
    }
  }
}

/** "h:mm" for prefilling a duration input. */
export function toClock(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  return `${Math.floor(s / 3600)}:${String(Math.floor((s % 3600) / 60)).padStart(2, "0")}`;
}

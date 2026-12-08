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

/** "1:02:03" / "45:10" / "3h 20m" style durations into seconds. */
export function parseDuration(text: string): number | null {
  const trimmed = text.trim().toLowerCase();
  const hm = /^(?:(\d+)\s*h)?\s*(?:(\d+)\s*m)?$/.exec(trimmed);
  if (hm && (hm[1] || hm[2])) return Number(hm[1] ?? 0) * 3600 + Number(hm[2] ?? 0) * 60;
  const parts = trimmed.split(":");
  if (parts.length < 2 || parts.length > 3 || parts.some((p) => !/^\d+$/.test(p))) return null;
  const nums = parts.map(Number);
  if (nums.slice(1).some((n) => n >= 60)) return null;
  return nums.reduce((total, n) => total * 60 + n, 0);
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
  return `${Math.floor(p)}% ${verb}`;
}

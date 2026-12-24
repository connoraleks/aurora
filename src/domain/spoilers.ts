/**
 * Spoiler rules. The database enforces these in RLS (see comments_select in
 * supabase/migrations); this module mirrors them so clients can explain what's hidden.
 */

import { reachPercent } from "./progress";

export interface ReaderPosition {
  percent: number;
  finished: boolean;
  spoilerShield: boolean;
}

export function effectivePosition(reader: ReaderPosition | null): number {
  if (!reader) return 0;
  if (reader.finished || !reader.spoilerShield) return 100;
  return reader.percent;
}

export function canSeeAnchor(anchorPercent: number, reader: ReaderPosition | null): boolean {
  return anchorPercent <= effectivePosition(reader);
}

/** Replies are never less spoilery than their parent. */
export function replyAnchor(requested: number, parentAnchor: number): number {
  return Math.max(requested, parentAnchor);
}

export function lockedMessage(lockedCount: number, nextLockedPercent: number | null): string | null {
  if (lockedCount <= 0) return null;
  const noun = lockedCount === 1 ? "comment" : "comments";
  const where = nextLockedPercent == null ? "" : `, the next at ${reachPercent(nextLockedPercent)}%`;
  return `${lockedCount} ${noun} further ahead${where}. Keep reading to unlock.`;
}

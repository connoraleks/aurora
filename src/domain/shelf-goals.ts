/**
 * "Read certain books": a goal to read every book on one of your shelves, by a day if you like.
 * The iPhone app mirrors this in ios/Aurora/Domain/ShelfGoal.swift.
 */
import { planDate } from "./finish-by";
import { daysBetween } from "./stats";

export interface ShelfGoal {
  /** The shelf (a collection) whose books you want to read. */
  shelfId: string;
  /** YYYY-MM-DD, or null for whenever you get there. */
  finishBy: string | null;
}

export interface ShelfGoalCount {
  finished: number;
  total: number;
}

/** How many of the shelf's books are read. */
export function countFinished(statuses: readonly string[]): ShelfGoalCount {
  return { finished: statuses.filter((s) => s === "finished").length, total: statuses.length };
}

/** The covers' order: finished ones first, then what you're reading, then the shelf's own order. */
export function goalOrder<T extends { status: string }>(books: readonly T[]): T[] {
  const rank = (b: T) => (b.status === "finished" ? 0 : b.status === "reading" ? 1 : 2);
  return [...books].sort((a, b) => rank(a) - rank(b));
}

/** "2 of 5 finished, by March 20". */
export function shelfGoalLine({ finished, total }: ShelfGoalCount, finishBy: string | null, today: string): string {
  if (total === 0) return "Nothing on this shelf yet";
  if (finished >= total) return total === 1 ? "Finished" : `All ${total} finished`;
  const count = `${finished} of ${total} finished`;
  if (!finishBy) return count;
  return finishBy < today ? `${count}. ${planDate(finishBy, today)} has passed.` : `${count}, by ${planDate(finishBy, today)}`;
}

/** How often to finish one: "One every 4 weeks gets you there". Null without a day ahead, or with nothing left. */
export function shelfGoalPace({ finished, total }: ShelfGoalCount, finishBy: string | null, today: string): string | null {
  const left = total - finished;
  if (left <= 0 || !finishBy || finishBy < today) return null;
  const days = daysBetween(today, finishBy) + 1;
  // Rounded down, so keeping to it always gets you there in time.
  const each = Math.floor(days / left);
  if (left === 1) return "One to go";
  if (each < 1) return `${Math.ceil(left / days)} a day gets you there`;
  const every = each === 1 ? "a day" : each < 14 ? `every ${each} days` : `every ${Math.floor(each / 7)} weeks`;
  return `One ${every} gets you there`;
}

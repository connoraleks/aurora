import { planDate } from "./finish-by";
import { dayKey, daysBetween } from "./days";

/**
 * A club's next book: what won the vote or waits in Up next, and starting it. The club reads one
 * book at a time and decides when it's done with it, so nothing starts by itself: an admin does
 * it, from the Winner step, the club page or its Books page. The iPhone's is ClubBooks.swift:
 * same words.
 */

/** What starting a book asks first. `current` is the book being read, which ends; null for none. */
export function startBookQuestion(next: string, current: string | null): { question: string; detail?: string } {
  return {
    question: `Start ${next} now?`,
    detail: current ? `${current} moves to the club's finished books. Its discussion stays open, and everyone keeps their own place.` : undefined,
  };
}

/** Under the question, before the buttons. */
export const START_TELLS = "Everyone in the club gets a note that it started.";
export const NOT_YET = "Not yet";

/** "3 of 5 have finished it", for whoever decides when the club moves on. */
export function finishedCount(done: number, members: number): string {
  if (members <= 1) return done > 0 ? "You've finished it" : "You haven't finished it yet";
  if (done <= 0) return "Nobody has finished it yet";
  if (done >= members) return "Everyone has finished it";
  return `${done} of ${members} ${done === 1 ? "has" : "have"} finished it`;
}

/** Under the Start button. */
export const waitsUntilStarted = (title: string): string => `${title} waits in Up next until you start it.`;

/** For members, who can't start it: what it's waiting for. */
export function startsWhen(current: string | null, count: string): string {
  return current ? `An admin starts it when the club is done with ${current}. ${count}.` : "An admin starts it when the club is ready.";
}

/** The winner on the club's page while it waits. One book on its own is chosen, not voted for. */
export function winnerRow({ title, nominations, isAdmin, current }: { title: string; nominations: number; isAdmin: boolean; current: string | null }): { title: string; detail: string } {
  return {
    title: nominations > 1 ? `${title} won the vote` : `${title} is next`,
    detail: isAdmin ? "Up next, when you're ready" : current ? `Up next, after ${current}` : "Up next",
  };
}

/** Under the winner once the club reads it: "Started today. Finish by January 31." */
export function startedLine({ startedAt, finishBy, today, timeZone }: { startedAt: string | null; finishBy: string | null; today: string; timeZone: string }): string {
  const day = startedAt ? dayKey(startedAt, timeZone) : null;
  const began = day && (daysBetween(day, today) <= 0 ? "Started today." : `Started ${planDate(day, today)}.`);
  return [began, finishBy && `Finish by ${planDate(finishBy, today)}.`].filter(Boolean).join(" ");
}

import { mixColors, rgbOf, toHex, type RGB } from "./color";
import { percentText, wholePercent } from "./progress";
import { GOAL_LIMITS } from "./stats";
import { formatCount } from "./words";

/**
 * Home's "Fill your 2027 shelf" card: a yearly goal in books, drawn as a shelf with one book for
 * each. Everything the card says and draws is worked out here; the iPhone app has the same rules in
 * ios/Aurora/Domain/GoalShelf.swift. When the card shows is goalPromptYear's (stats.ts).
 */

/** Goals the card offers with one tap, and how often each one is. */
const PICKS = [
  { books: 12, says: "1 a month" },
  { books: 24, says: "2 a month" },
  { books: 52, says: "1 a week" },
] as const;

export interface GoalPick {
  books: number;
  /** "1 a month", "like 2026". */
  says: string;
}

export const clampGoalBooks = (books: number) => Math.min(GOAL_LIMITS.books.max, Math.max(1, Math.round(books)));

/** The goals to tap, smallest first: three usual ones, and as many as the reader finished in the year before. */
export function goalPicks(year: number, lastYear: number | null): GoalPick[] {
  const like = { books: lastYear ?? 0, says: `like ${year - 1}` };
  if (like.books < 1 || like.books > GOAL_LIMITS.books.max) return [...PICKS];
  return [...PICKS.filter((p) => p.books !== like.books), like].sort((a, b) => a.books - b.books);
}

/** The number the card starts at: the usual goal that asks for no fewer books than last year, or last year's own count past those. */
export function goalStart(lastYear: number | null): number {
  const before = lastYear ?? 0;
  return clampGoalBooks([12, 24].find((books) => books >= before) ?? before);
}

/** How often that is: "About 2 a month", "About 1 every 3 months", "About 1 a week". */
export function goalRateText(books: number): string {
  if (books === 1) return "One in the whole year";
  const half = (n: number) => Math.round(n * 2) / 2;
  if (books < 12) {
    const months = Math.round(12 / books);
    return months > 1 ? `About 1 every ${months} months` : "About 1 a month";
  }
  if (books < 52) return `About ${half(books / 12)} a month`;
  return books < 365 ? `About ${half(books / 52)} a week` : `About ${half(books / 365)} a day`;
}

/** "6 more than 2026", or null when nothing was finished that year. With `soFar` (December) that year isn't over. */
export function goalVersusText(books: number, year: number, lastYear: number | null, soFar = false): string | null {
  if (!lastYear) return null;
  const more = books - lastYear;
  const than = `${year - 1}${soFar ? " so far" : ""}`;
  if (more === 0) return `Same as ${than}`;
  return `${formatCount(Math.abs(more))} ${more > 0 ? "more" : "fewer"} than ${than}`;
}

/** What the card says once the goal is set: what fills the next spot on the shelf. */
export function goalNextText(goal: {
  books: number;
  finished: number;
  /** The book being read, if it counts toward the goal. */
  book: { title: string; percent: number } | null;
  startsLater: boolean;
}): string {
  if (goal.startsLater) return "Your goal is set. It starts January 1.";
  if (goal.finished >= goal.books) return "Goal reached!";
  const spot = goal.finished === 0 ? "the first spot" : "the next spot";
  if (!goal.book) return `Finish a book to fill ${spot}.`;
  return wholePercent(goal.book.percent) < 1
    ? `Finish ${goal.book.title} to fill ${spot}.`
    : `${goal.book.title} is ${percentText(goal.book.percent)} of the way to ${spot}.`;
}

/** The most books the shelf draws: past these it's simply full. */
export const GOAL_SHELF_MAX = 90;

export interface GoalSpine {
  /** How tall it stands, as a share of its row above the board. */
  height: number;
  color: string;
}

export interface GoalShelf {
  /** How many books a full row holds, which every row is spaced for. */
  perRow: number;
  rows: GoalSpine[][];
}

/** The aurora's own three colors: the shelf and its books look the same on Night, Paper and a theme. */
const AURORA = ["#e8a44a", "#d9645a", "#7b5ea7"].map(rgbOf);

/** A color along the aurora, from 0 to 1. */
function auroraAt(t: number): RGB {
  const second = t >= 0.5;
  return second ? mixColors(AURORA[1], AURORA[2], t * 2 - 1) : mixColors(AURORA[0], AURORA[1], t * 2);
}

/**
 * The shelf for a goal: up to 30 books on one board, up to 60 on two, and past that 45 to a board.
 * Together they run through the aurora's colors, each a little lighter or darker and taller or
 * shorter than the one beside it, always in the same way.
 */
export function goalShelf(books: number): GoalShelf {
  const count = Math.min(clampGoalBooks(books), GOAL_SHELF_MAX);
  const boards = count <= 30 ? 1 : 2;
  const perRow = boards === 1 ? count : count <= 60 ? 30 : 45;
  const spines = Array.from({ length: count }, (_, i): GoalSpine => {
    const tall = ((i * 2654435761) % 4294967296) / 4294967296;
    const light = 0.84 + (((i * 40503 + 77) % 97) / 97) * 0.26;
    const [r, g, b] = auroraAt(count > 1 ? i / (count - 1) : 0);
    return {
      height: Math.round((boards === 1 ? 0.66 : 0.7) * (1 + tall * 0.24) * 1000) / 1000,
      color: toHex([r * light, g * light, b * light]),
    };
  });
  return { perRow, rows: Array.from({ length: boards }, (_, row) => spines.slice(row * perRow, (row + 1) * perRow)) };
}

/** How full each spot is once the goal is set, 0 to 1: the books finished, then the one being read. */
export function goalSpots(books: number, finished: number, percent: number | null): number[] {
  const count = Math.min(clampGoalBooks(books), GOAL_SHELF_MAX);
  return Array.from({ length: count }, (_, i) => (i < finished ? 1 : i === finished ? wholePercent(percent ?? 0) / 100 : 0));
}

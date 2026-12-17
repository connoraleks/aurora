/**
 * Arrange Home: the cards a reader can put in their own order or switch off
 * (user_settings.home_order and home_hidden). The greeting, New for you and the first-day
 * cards aren't on the list; they stay where they are. The iPhone app follows the same rules
 * in ios/Aurora/Domain/HomeArrangement.swift (a test keeps the two in step).
 */

/** Every card, in the usual order. */
export const HOME_CARDS = ["league", "friends", "current", "week", "also", "clubs", "next"] as const;
export type HomeCard = (typeof HOME_CARDS)[number];

export const HOME_CARD_LABELS: Record<HomeCard, string> = {
  league: "Last week's league",
  friends: "Reading now",
  current: "Continue reading",
  week: "This week",
  also: "Also reading",
  clubs: "Your clubs",
  next: "Up next",
};

export const HOME_CARD_HINTS: Record<HomeCard, string> = {
  league: "How your friends' league ended, on Mondays",
  friends: "Friends who are reading right now",
  current: "The book you're in, ready to pick up",
  week: "Your streak, the week's reading and your goal",
  also: "The other books you have on the go",
  clubs: "Your clubs and what they're reading",
  next: "The next books on your list",
};

/** Cards that run the full width of Home; the others sit two to a row when there's room. */
const WIDE = new Set<HomeCard>(["league", "friends", "next"]);
/** The short strips that usually open Home; the first-day cards come right after them. */
const STRIPS = new Set<HomeCard>(["league", "friends"]);
const KNOWN = new Set<string>(HOME_CARDS);

export interface HomeArrangement {
  /** Every card, in the reader's order. */
  order: HomeCard[];
  hidden: HomeCard[];
}

export const DEFAULT_HOME: HomeArrangement = { order: [...HOME_CARDS], hidden: [] };

const keys = (raw: unknown): HomeCard[] => {
  const out: HomeCard[] = [];
  for (const k of Array.isArray(raw) ? raw : []) {
    if (typeof k === "string" && KNOWN.has(k) && !out.includes(k as HomeCard)) out.push(k as HomeCard);
  }
  return out;
};

/**
 * Home's arrangement from what's stored: the reader's order, with any card they never placed
 * (a Home that was never arranged, or a card added since) right after the card it usually
 * follows. The usual first card has nothing to follow and goes last, which keeps the reader's
 * own first card first.
 */
export function resolveHome(order: unknown, hidden: unknown): HomeArrangement {
  const placed = keys(order);
  for (const [i, k] of HOME_CARDS.entries()) {
    if (placed.includes(k)) continue;
    // By now every card before this one in the usual order is placed.
    if (i === 0) placed.push(k);
    else placed.splice(placed.indexOf(HOME_CARDS[i - 1]) + 1, 0, k);
  }
  return { order: placed, hidden: keys(hidden) };
}

/** True while the cards are in the usual order (some may be hidden). */
export function isUsualHomeOrder(home: HomeArrangement): boolean {
  return home.order.length === HOME_CARDS.length && home.order.every((k, i) => k === HOME_CARDS[i]);
}

/** The cards Home shows, top to bottom. */
export function shownHomeCards(home: HomeArrangement): HomeCard[] {
  return home.order.filter((k) => !home.hidden.includes(k));
}

/** What to store: nothing when Home is in the usual order with nothing hidden. */
export function homeToStore(home: HomeArrangement): { order: HomeCard[]; hidden: HomeCard[] } {
  return { order: isUsualHomeOrder(home) ? [] : home.order, hidden: home.order.filter((k) => home.hidden.includes(k)) };
}

/** How many of the cards at the top are short strips (the league, friends reading now). */
export function homeStripCount(cards: readonly HomeCard[]): number {
  const firstCard = cards.findIndex((k) => !STRIPS.has(k));
  return firstCard < 0 ? cards.length : firstCard;
}

/**
 * Home's rows where two cards fit side by side: a full-width card has its own row, the
 * others pair up in order, and one left without a partner takes the whole row.
 */
export function homeRows(cards: readonly HomeCard[]): HomeCard[][] {
  const rows: HomeCard[][] = [];
  let waiting: HomeCard | null = null;
  for (const card of cards) {
    if (WIDE.has(card)) {
      if (waiting) rows.push([waiting]);
      waiting = null;
      rows.push([card]);
    } else if (waiting) {
      rows.push([waiting, card]);
      waiting = null;
    } else {
      waiting = card;
    }
  }
  if (waiting) rows.push([waiting]);
  return rows;
}

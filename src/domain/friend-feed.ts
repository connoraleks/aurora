/**
 * "What friends are reading" shows one row per friend, per book, per day, not one per log. A day
 * ends at midnight where the person looking is, so an evening's reading is one row for them.
 * The iPhone reader syncs every page turn and readers often nudge their place back, so the raw
 * log reads "66%, 75%, 76%, 75%, 74%..." for one evening. Mirrored in
 * ios/Aurora/Domain/FriendFeed.swift.
 */

import { dayKey } from "./days";

export interface FeedEvent {
  id: number;
  percent: number;
  created_at: string;
  user: { id: string } | null;
  book: { id: string } | null;
}

export interface CollapsedEvent<E extends FeedEvent> {
  /** The day's latest log: its percent, time and cheers are what the row shows. */
  latest: E;
  /** Points gained since the last log before that day, when that log was loaded. */
  gain: number | null;
}

/**
 * Collapses newest-first progress logs to one entry per friend, book and day, in `timeZone` (the
 * viewer's). A day that only
 * moved someone back (or nowhere) is dropped, unless that is when they finished.
 */
export function collapseFriendActivity<E extends FeedEvent>(
  events: E[],
  timeZone: string,
  limit = 20,
): CollapsedEvent<E>[] {
  const days = events.map((e) => dayKey(e.created_at, timeZone));
  const out: CollapsedEvent<E>[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < events.length && out.length < limit; i++) {
    const e = events[i];
    if (!e.user || !e.book) continue;
    const pair = `${e.user.id}:${e.book.id}`;
    const key = `${pair}:${days[i]}`;
    if (seen.has(key)) continue;
    seen.add(key);
    // The newest log for this pair from an earlier day is the baseline.
    const before = events.find((o, j) => j > i && o.user?.id === e.user!.id && o.book?.id === e.book!.id && days[j] !== days[i]);
    const gain = before ? e.percent - before.percent : null;
    const finishedNow = e.percent >= 100 && (!before || before.percent < 100);
    if (gain !== null && gain < 1 && !finishedNow) continue;
    out.push({ latest: e, gain });
  }
  return out;
}

/** "+10%" beside a row, only when it adds something. */
export function gainLabel(gain: number | null, percent: number): string | null {
  if (gain === null || percent >= 100) return null;
  const points = Math.floor(gain);
  return points >= 1 ? `+${points}%` : null;
}

/** A quote a friend saved, as the feed reads it: when, who, and from which book. Never the passage. */
export interface QuoteSave {
  id: string;
  created_at: string;
  user: { id: string } | null;
  book: { id: string } | null;
}

export interface QuoteFeedRow<Q extends QuoteSave> {
  /** The day's newest save: its time is what the row shows. */
  latest: Q;
  /** How many quotes that friend saved from that book that day. */
  count: number;
}

/**
 * Collapses newest-first quote saves to one row per friend, book and day (the viewer's), counting
 * the quotes: "Sam saved 3 quotes from Dune", not three rows.
 */
export function collapseQuoteSaves<Q extends QuoteSave>(saves: Q[], timeZone: string, limit = 20): QuoteFeedRow<Q>[] {
  const rows = new Map<string, QuoteFeedRow<Q>>();
  for (const save of saves) {
    if (!save.user || !save.book) continue;
    const key = `${save.user.id}:${save.book.id}:${dayKey(save.created_at, timeZone)}`;
    const row = rows.get(key);
    if (row) row.count += 1;
    else if (rows.size < limit) rows.set(key, { latest: save, count: 1 });
  }
  return [...rows.values()];
}

/** "saved a quote from" or "saved 3 quotes from", between the friend's name and the book's title. */
export function quoteFeedVerb(count: number): string {
  return count === 1 ? "saved a quote from" : `saved ${count} quotes from`;
}

/**
 * Finishing a book shows in Activity once, as the card friends can cheer and answer (see
 * domain/reviews), so the progress row for the same finish steps aside. A finish with no card
 * (the copy went back to Reading, say) keeps its row.
 */
export function withoutCardFinishes<E extends FeedEvent>(events: E[], cards: readonly { user: { id: string }; book: { id: string } }[]): E[] {
  const carded = new Set(cards.map((c) => `${c.user.id}:${c.book.id}`));
  return events.filter((e) => !(e.percent >= 100 && e.user && e.book && carded.has(`${e.user.id}:${e.book.id}`)));
}

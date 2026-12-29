/**
 * Search's "Top Results": the best of every kind (your books, the catalog's, series, comics,
 * authors, people, clubs, pages of the app) in one list, so nobody has to say first what they're
 * looking for. Mirrored on iPhone in ios/Aurora/Domain/TopResults.swift; the tests on both sides
 * check the same cases.
 */
import { authorKey, authorMatch, type AuthorResult } from "./author-search";
import { matchScore, searchWords } from "./search";

/** The kinds, in the order they stand when they fit equally well. */
export const TOP_KINDS = ["library", "series", "book", "author", "comic", "club", "person", "place"] as const;
export type TopKind = (typeof TOP_KINDS)[number];

/** How many of a kind the list takes: its own category has the rest. */
const MOST: Record<TopKind, number> = { library: 5, series: 3, book: 8, author: 3, comic: 3, club: 3, person: 3, place: 2 };

export interface TopEntry<T> {
  item: T;
  /** How well it fits: see matchScore. */
  score: number;
  /** Yours already: your book, your club, a friend. Goes before a stranger that fits as well. */
  own?: boolean;
}

export interface TopGroup<T> {
  kind: TopKind;
  /** Best first, as its own search ranks them. */
  entries: TopEntry<T>[];
}

/**
 * One list out of the groups. Each kind's best match leads, best fit first, so a glance shows
 * everything the words could mean; a kind that only fits by the way (an author's books, when you
 * typed their name) waits. After those comes the rest, always the kind whose next one fits best.
 * Within a kind the order it came in stays.
 */
export function topResults<T>(groups: readonly TopGroup<T>[]): T[] {
  const lines = groups
    .filter((g) => g.entries.length > 0)
    .map((g) => ({ rank: TOP_KINDS.indexOf(g.kind), entries: g.entries.slice(0, MOST[g.kind]) }))
    .sort((a, b) => a.rank - b.rank);
  type Next = { entries: TopEntry<T>[]; rank: number };
  const before = (a: Next, b: Next) =>
    b.entries[0].score - a.entries[0].score || Number(!!b.entries[0].own) - Number(!!a.entries[0].own) || a.rank - b.rank;

  const list = lines
    .filter((g) => g.entries[0].score >= 2)
    .sort(before)
    .map((g) => g.entries[0].item);
  let rest = lines.map((g) => (g.entries[0].score >= 2 ? { ...g, entries: g.entries.slice(1) } : g)).filter((g) => g.entries.length > 0);
  while (rest.length > 0) {
    const next = [...rest].sort(before)[0];
    list.push(next.entries[0].item);
    rest = rest.map((g) => (g === next ? { ...g, entries: g.entries.slice(1) } : g)).filter((g) => g.entries.length > 0);
  }
  return list;
}

/** A thing the catalog or the server found: what it found it by may not be in the title, but it fits. */
export function foundScore(query: string, title: string, others: (string | null | undefined)[] = []): number {
  return Math.max(1, matchScore(query, title, others));
}

/** Fewer readers than this, and an author the catalog found is probably a namesake of what you meant. */
const KNOWN_READS = 500;

/**
 * How well an author fits. Their last name alone is how people ask for an author, so it counts
 * as much as the start of a title. One hardly anybody reads waits behind everything else, unless
 * you have their books or typed their whole name.
 */
export function authorScore(query: string, author: Pick<AuthorResult, "name" | "libraryCount" | "reads">): number {
  const fit = Math.max(1, authorMatch(query, author.name));
  const typed = searchWords(query);
  const words = searchWords(author.name);
  const score = words.length > typed.length && words.slice(-typed.length).join(" ") === typed.join(" ") ? Math.max(3, fit) : fit;
  if (author.libraryCount > 0 || (author.reads ?? 0) >= KNOWN_READS) return score;
  return score === 4 && typed.length > 1 ? score : 1;
}

/** Someone on Book Worms, by their name or their @username. */
export function personScore(query: string, person: { display_name: string; username: string }): number {
  return Math.max(foundScore(query, person.display_name), matchScore(query.replace(/^\s*@/, ""), person.username));
}

/**
 * The author to add when you typed a book's or a series' title: "dune" also offers Frank Herbert.
 * Null when an author already fits what you typed, or nothing's title starts with it.
 * `titles` are the best of your books, the catalog's and the series.
 */
export function authorOfTop(authors: readonly TopEntry<{ name: string }>[], titles: readonly { score: number; author?: string | null }[]): string | null {
  if (authors.some((a) => a.score >= 2)) return null;
  const best = titles.filter((t) => t.score >= 3 && t.author?.trim()).sort((a, b) => b.score - a.score)[0];
  return best?.author?.trim() ?? null;
}

/** The authors with that one put first, once. */
export function withAuthorOfTop<T extends { name: string }>(authors: readonly TopEntry<T>[], name: string | null, make: (name: string) => T): TopEntry<T>[] {
  if (!name) return [...authors];
  const known = authors.find((a) => authorKey(a.item.name) === authorKey(name));
  return [{ item: known?.item ?? make(name), score: 2, own: known?.own }, ...authors.filter((a) => a !== known)];
}

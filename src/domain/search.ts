/**
 * The Search tab's local half: matching your own library and clubs as you type, with no trip
 * to a catalog. The iPhone app does the same in Domain/SearchMatch.swift (keep the two in step;
 * search.test.ts and SearchMatchTests.swift check the same cases).
 *
 * A thing matches when every word you typed starts a word of its title, author, series or
 * name, so "doc sle" finds Doctor Sleep and "king" finds Stephen King, while "ing" finds
 * neither. Accents and punctuation don't count ("eowyn" finds Éowyn, "dont" finds Don't).
 */

/** Lowercase words with accents and punctuation taken off: "Don't Panic!" -> ["dont", "panic"]. */
export function searchWords(text: string): string[] {
  return text
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/['’]/g, "")
    .split(/[^\p{L}\p{N}]+/u)
    .filter(Boolean);
}

/**
 * How well `query` fits a thing, 0 when it doesn't: 4 = the title (or name) is exactly what
 * you typed, 3 = the title starts with it, 2 = every word starts a word of the title, 1 =
 * every word starts a word somewhere (title, author, series).
 */
export function matchScore(query: string, title: string, others: (string | null | undefined)[] = []): number {
  const q = searchWords(query);
  if (q.length === 0) return 0;
  const t = searchWords(title);
  const joinedQ = q.join(" ");
  const joinedT = t.join(" ");
  if (joinedT === joinedQ) return 4;
  if (joinedT.startsWith(joinedQ)) return 3;
  const fits = (words: string[]) => q.every((part) => words.some((w) => w.startsWith(part)));
  if (fits(t)) return 2;
  const all = [...t, ...others.flatMap((o) => (o ? searchWords(o) : []))];
  return fits(all) ? 1 : 0;
}

export interface LibraryItem {
  title: string;
  authors: string[];
  series_name?: string | null;
}

/** The best `limit` matches, best first; ties keep the order they came in (most recent first). */
export function bestMatches<T>(query: string, items: T[], score: (item: T) => number, limit: number): T[] {
  return items
    .map((item, i) => ({ item, i, s: score(item) }))
    .filter((x) => x.s > 0)
    .sort((a, b) => b.s - a.s || a.i - b.i)
    .slice(0, limit)
    .map((x) => x.item);
}

/**
 * One book, however two lists spell it: its title and first author as plain words. Search uses
 * it to leave a book out of "Books" when the same book is already shown under "In your library".
 */
export function bookKey(title: string, firstAuthor?: string | null): string {
  return `${searchWords(title).join(" ")}|${searchWords(firstAuthor ?? "").join(" ")}`;
}

/**
 * Catalog results without the ones already listed above them: a result that is on your shelf
 * (`shelf` set) and matches a library row by title and first author.
 */
export function withoutShown<T extends { title: string; authors: string[]; shelf?: string | null }>(results: T[], shownKeys: readonly string[]): T[] {
  const shown = new Set(shownKeys);
  return results.filter((r) => !(r.shelf && shown.has(bookKey(r.title, r.authors[0]))));
}

/** Your own books that fit what you typed. */
export function matchLibrary<T extends { book: LibraryItem }>(query: string, entries: T[], limit = 20): T[] {
  return bestMatches(query, entries, (e) => matchScore(query, e.book.title, [...e.book.authors, e.book.series_name]), limit);
}

/** Your clubs (clubs are private, so only the ones you're in) that fit what you typed. */
export function matchClubs<T extends { name: string; description?: string | null }>(query: string, clubs: T[], limit = 10): T[] {
  return bestMatches(query, clubs, (c) => matchScore(query, c.name, [c.description]), limit);
}

/** What the Search tab can narrow to. "all" shows a few of each. */
export const SEARCH_SCOPES = ["all", "books", "comics", "people", "clubs"] as const;
export type SearchScope = (typeof SEARCH_SCOPES)[number];

export const SEARCH_SCOPE_LABELS: Record<SearchScope, string> = {
  all: "All",
  books: "Books",
  comics: "Comics",
  people: "People",
  clubs: "Clubs",
};

export function searchScope(value: unknown): SearchScope {
  return SEARCH_SCOPES.includes(value as SearchScope) ? (value as SearchScope) : "all";
}

/** Searches need two letters (the catalogs reject one). */
export const MIN_QUERY = 2;

/** Recent searches kept on this device, newest first, without repeats (case ignored). */
export function rememberSearch(recent: string[], query: string, keep = 8): string[] {
  const q = query.trim().replace(/\s+/g, " ").slice(0, 100);
  if (q.length < MIN_QUERY) return recent;
  return [q, ...recent.filter((r) => r.toLowerCase() !== q.toLowerCase())].slice(0, keep);
}

/** How a library result says where the book sits. */
export const LIBRARY_STATUS_LABELS: Record<string, string> = {
  reading: "Reading now",
  want_to_read: "Want to read",
  finished: "Read",
  did_not_finish: "Didn't finish",
};

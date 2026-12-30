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
 * `words` with neighbors joined where together they make one of `whole`: "spider", "man" become
 * "spiderman" next to someone who typed that. Whole words only, so "theme" doesn't find "The Mexican".
 */
function joinedTo(words: string[], whole: readonly string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < words.length; i += 1) {
    const run = [3, 2].find((n) => i + n <= words.length && whole.includes(words.slice(i, i + n).join("")));
    out.push(run ? words.slice(i, i + run).join("") : words[i]);
    if (run) i += run - 1;
  }
  return out;
}

/**
 * How well `query` fits a thing, 0 when it doesn't: 4 = the title (or name) is exactly what
 * you typed, 3 = the title starts with it, 2 = every word starts a word of the title, 1 =
 * every word starts a word somewhere (title, author, series). Two words count as one when the
 * other side writes them together: "spiderman" is "Spider-Man", and the other way around. A
 * title's leading "The" or "A" needn't be typed: "hobbit" is The Hobbit.
 */
export function matchScore(query: string, title: string, others: (string | null | undefined)[] = []): number {
  const typed = searchWords(query);
  if (typed.length === 0) return 0;
  const t = joinedTo(searchWords(title), typed);
  const rest = joinedTo(
    others.flatMap((o) => (o ? searchWords(o) : [])),
    typed,
  );
  const q = joinedTo(typed, [...t, ...rest]);
  const joinedQ = q.join(" ");
  const names = [t.join(" ")];
  if (t.length > 1 && ["the", "a", "an"].includes(t[0])) names.push(t.slice(1).join(" "));
  if (names.includes(joinedQ)) return 4;
  if (names.some((name) => name.startsWith(joinedQ))) return 3;
  const fits = (words: string[]) => q.every((part) => words.some((w) => w.startsWith(part)));
  if (fits(t)) return 2;
  return fits([...t, ...rest]) ? 1 : 0;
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

/** What Search can narrow to. "all" is Top Results: the best of every kind in one list. */
export const SEARCH_SCOPES = ["all", "books", "series", "comics", "authors", "people", "clubs"] as const;
export type SearchScope = (typeof SEARCH_SCOPES)[number];

export const SEARCH_SCOPE_LABELS: Record<SearchScope, string> = {
  all: "Top Results",
  books: "Books",
  series: "Series",
  comics: "Comics",
  authors: "Authors",
  people: "People",
  clubs: "Clubs",
};

export function searchScope(value: unknown): SearchScope {
  return SEARCH_SCOPES.includes(value as SearchScope) ? (value as SearchScope) : "all";
}

/** Searches need two letters (the catalogs reject one). */
export const MIN_QUERY = 2;

export interface SearchWords {
  /** How many of what was looked for are showing. */
  found: number;
  /** With anything else that fits and is listed above them, such as your own books. */
  listed?: number;
  /** What else to do when it isn't there: "add it by hand below". */
  orElse?: string;
}

/**
 * What a book search says under its results, or "" when the books speak for themselves. A search
 * that failed says so even with books showing: they may not be all of them. The iPhone app has
 * the same (Domain/SearchMatch.swift).
 */
export function searchSays(status: "idle" | "loading" | "error" | "done", { found, listed = found, orElse }: SearchWords): string {
  const or = orElse ? `, or ${orElse}` : "";
  if (status === "error") return `Book search isn't responding. Try again in a moment${or}.`;
  if (status === "done") return listed === 0 ? `No books match. Try fewer words${or}.` : "";
  return found === 0 ? "Searching…" : "";
}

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

/**
 * Places in the app that Search can take you to: typing "import" or "goal" finds the page, so
 * nobody has to remember which menu it's under. `words` are extra words a place answers to.
 * The iPhone app has the same list (Domain/SearchPlaces.swift) plus a few of its own.
 */
export interface SearchPlace {
  id: string;
  title: string;
  href: string;
  words: string;
}

export const SEARCH_PLACES: readonly SearchPlace[] = [
  { id: "import", title: "Import from Goodreads and more", href: "/shelf/import", words: "import goodreads storygraph hardcover audible csv" },
  { id: "settings", title: "Settings", href: "/settings", words: "account profile photo picture avatar password" },
  { id: "theme", title: "Theme and colors", href: "/profile/customize/theme", words: "theme dark light mode night paper background backdrop glow accent color font bookcase bookshelf" },
  { id: "make-it-yours", title: "Make it yours", href: "/make-it-yours", words: "customize personalize walkthrough bookcase shelf" },
  { id: "discover", title: "Discover", href: "/shelf/discover", words: "suggestions recommendations" },
  { id: "awards", title: "Book awards", href: "/shelf/discover/awards", words: "prize winners nominees pulitzer booker hugo nebula edgar newbery national" },
  { id: "messages", title: "Messages", href: "/messages", words: "chat message friend dm text inbox" },
  { id: "notifications", title: "Notifications", href: "/notifications", words: "alerts" },
  { id: "whats-new", title: "What's new", href: "/whats-new", words: "updates changes" },
  { id: "new-club", title: "Start a club", href: "/clubs/new", words: "new create club" },
  { id: "stats", title: "Reading stats", href: "/stats", words: "stats streak pages time" },
  { id: "numbers", title: "Your books in numbers", href: "/stats/numbers", words: "numbers genres decades ratings" },
  // Your own goals; a club's goal has its own page.
  { id: "goal", title: "Goals", href: "/goals", words: "reading goal yearly daily challenge target" },
  { id: "club-goal", title: "Club goal", href: "/goal", words: "goal club challenge" },
];

/**
 * "Can't find it? Add it by hand" from Search: the Add a book page with its by-hand form open,
 * the title filled in with what you typed, and Back returning to Search.
 */
export function byHandHref(typed: string): string {
  const title = typed.trim().slice(0, 200);
  return title ? `/books/add?from=search&title=${encodeURIComponent(title)}` : "/books/add?from=search";
}

/** The places whose title or extra words fit what you typed, best first. */
export function matchPlaces<T extends { title: string; words: string }>(query: string, places: readonly T[], limit = 3): T[] {
  return bestMatches(query, [...places], (p) => matchScore(query, p.title, [p.words]), limit);
}

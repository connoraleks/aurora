import { parseOpenLibrary, type BookCandidate } from "./book-search";
import { spellFractions } from "./covers";
import { genresFromSubjects } from "./genres";
import { firstName, listedShort } from "./words";
import { inLanguage, titlesOf, workSubtitle } from "./work-language";

/**
 * Discover: suggestion rows for the Library tab. Pure helpers (keys, parsing, ranking), so
 * they're unit-tested without the network. Network and database calls are in
 * src/lib/discovery.ts.
 */

export type RowId =
  | "series"
  | "together"
  | "picked"
  | "friends"
  | "loved"
  | "genre"
  | "clubs"
  | "awards"
  | "trending"
  | "more"
  // A club's Wishlists page (src/domain/club-wishlists.ts).
  | "wishes"
  | "member"
  // One year (or decade) of an award's page (src/lib/awards.ts).
  | "award";

export interface OutsideRating {
  average: number;
  count: number;
  source: "Open Library" | "Google Books" | "Book Worms";
}

export interface SuggestionPerson {
  username: string;
  displayName: string;
  avatarUrl: string | null;
  /** 1-10, half stars. */
  rating: number;
}

export type ShelfStatus = "want_to_read" | "reading" | "finished" | "did_not_finish";

export interface Suggestion {
  /** 'ol:OL45804W' or 'tx:<title key>': what "Not for me" stores. */
  key: string;
  /** The catalog book, when Book Worms already has it. */
  bookId: string | null;
  /** What "Want to read" adds when the book isn't in the catalog yet. */
  candidate: BookCandidate;
  /** One line on why it's here: "Maya rated it 4.5★". Empty when the row's title says it all. */
  reason: string;
  people: SuggestionPerson[];
  rating: OutsideRating | null;
  pages: number | null;
  moods: string[];
  /** Genre slugs, when known (src/domain/genres.ts). */
  genres: string[];
  /** Friends and clubmates who want or loved it: "Sam wants to read this too". */
  social: string | null;
  /** Already on the reader's shelf (want to read): the card offers Start reading. */
  onShelf?: boolean;
  /** Where the reader has it, on a page that shows their own books among the rest (an award's). */
  shelf?: ShelfStatus;
  /** Part of a list that stays whole, such as an award's year: nothing to turn down. */
  whole?: boolean;
  /** Up for an award without winning it: said more quietly than the winners around it. */
  runnerUp?: boolean;
  /** On this club's Wishlists page: "Want to read" counts on the list the reader brought there. */
  clubId?: string;
}

export interface SuggestionRow {
  id: RowId;
  title: string;
  /** Small print under the title, such as the source. */
  note: string | null;
  items: Suggestion[];
}

// ---------------------------------------------------------------------------
// Keys: the same rules as app.book_title_key / app.book_match_key in SQL
// ---------------------------------------------------------------------------

/** "The Name of the Wind: Kingkiller Chronicle" by "Patrick Rothfuss" -> "nameofthewind|rothfuss" */
export function bookTitleKey(title: string, authors: string[]): string {
  const t = spellFractions(title)
    .trim()
    .toLowerCase()
    .replace(/\s*[:([].*$/, "")
    .replace(/^(the|a|an)\s+/, "")
    .replace(/[^\p{L}\p{N}]+/gu, "");
  const first = (authors[0] ?? "").trim();
  const surname = first.includes(",") ? first.split(",")[0] : first.replace(/^.*\s/, "");
  return `${t}|${surname.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, "")}`;
}

const WORK_ID = /^OL\d+W$/;

/** The key one book has across editions: its Open Library work, else title + author. */
export function matchKey(openLibraryId: string | null | undefined, title: string, authors: string[]): string {
  return openLibraryId && WORK_ID.test(openLibraryId) ? `ol:${openLibraryId}` : `tx:${bookTitleKey(title, authors)}`;
}

/** Every key a book could be known by, so a shelf copy in another edition still matches. */
export function keysFor(openLibraryId: string | null | undefined, title: string, authors: string[]): string[] {
  const keys = [`tx:${bookTitleKey(title, authors)}`];
  if (openLibraryId && WORK_ID.test(openLibraryId)) keys.unshift(`ol:${openLibraryId}`);
  return keys;
}

// ---------------------------------------------------------------------------
// Open Library
// ---------------------------------------------------------------------------

/**
 * A work's best edition in the reader's language (the search's `lang`): what gives a suggestion
 * its title and cover, and says whether they can read it.
 */
export const EDITION_FIELDS =
  "editions,editions.key,editions.title,editions.subtitle,editions.cover_i,editions.language,editions.isbn,editions.publisher";

/** Search fields for suggestion lists: the book search's, plus ratings and reading-log counts. */
export const OPEN_LIBRARY_DISCOVER_FIELDS =
  "key,title,subtitle,author_name,first_publish_year,isbn,cover_i,number_of_pages_median," +
  "ratings_average,ratings_count,want_to_read_count,already_read_count,subject," +
  EDITION_FIELDS;

export interface OpenLibraryWork {
  candidate: BookCandidate;
  rating: OutsideRating | null;
  wantToRead: number | null;
  genres: string[];
}

const count = (v: unknown): number | null =>
  typeof v === "number" && Number.isFinite(v) && v >= 0 ? Math.round(v) : null;

/** Ratings need a few votes before they mean much; below this we leave the chip off. */
export const MIN_OUTSIDE_RATINGS = 10;

export function openLibraryRating(doc: Record<string, unknown>): OutsideRating | null {
  const average = typeof doc.ratings_average === "number" ? doc.ratings_average : null;
  const n = count(doc.ratings_count);
  if (average === null || n === null || n < MIN_OUTSIDE_RATINGS || average <= 0 || average > 5) return null;
  return { average: Math.round(average * 10) / 10, count: n, source: "Open Library" };
}

/**
 * Box sets, omnibuses, "Works (A / B / C)", bilingual and study-guide editions: odd copies
 * nobody should be pointed to, when the book itself (or the series' first book) exists.
 * Not for comics: collected editions and omnibuses are how most people read those
 * (see isOddEdition).
 */
export function isCollection(title: string, subtitle?: string | null): boolean {
  const text = subtitle ? `${title}: ${subtitle}` : title;
  return (
    // Several titles in one: "Works (Hitch Hiker's Guide to the Galaxy / Restaurant at …)".
    /\s\/\s/.test(text) ||
    /^(the\s+)?(complete|collected|selected)\b|\bworks\s*\(/i.test(text) ||
    /\b(box(ed)?[\s-]?set|omnibus|anthology|collection|complete (series|works|novels|stories|saga)|books? \d+\s*(-|–|to|&|and)\s*\d+|vol(ume)?s?\.? \d+\s*(-|–|to|&)\s*\d+|trilogy\b.*\(|\d+ books in \d+|\d+[\s-]?in[\s-]?1\b|novels? in one|(two|three|four|five|six|seven) (novels|books)\b)/i.test(
      text,
    ) ||
    /\bultimate\b.*\b(guide|collection|edition)\b|\b(sparknotes|cliffs ?notes|study guide|summary (of|and analysis)|reader'?s guide)\b/i.test(
      text,
    )
  );
}

/**
 * Graded readers and retellings for language learners: "Oxford Bookworms Library: The
 * Canterville Ghost", "1984 (adaptation)", "A Scandal in Bohemia [adaptation]", Penguin
 * Readers. Never what a reader of the real book wants pointed at.
 */
export function isGradedReader(title: string, subtitle?: string | null): boolean {
  const text = subtitle ? `${title}: ${subtitle}` : title;
  return (
    /[([]\s*(adaptation|adapted|abridged|retold|simplified|graded reader)\b[^)\]]*[)\]]/i.test(text) ||
    /\b(oxford bookworms|bookworms library|penguin (active )?readers|penguin readers|pearson english readers|longman (classics|readers)|macmillan (readers|english)|cambridge (english readers|experience readers|discovery)|black cat (green apple|reading)|helbling readers|easystarts|graded readers?|ladybird readers|oxford (graded |progressive )?(english )?readers)\b/i.test(
      text,
    )
  );
}

/** A collection that isn't a comic: comics' collected editions and omnibuses stay. */
export function isOddEdition(
  title: string,
  subtitle: string | null | undefined,
  genres: string[],
  comic = false,
): boolean {
  if (isGradedReader(title, subtitle)) return true;
  return !comic && !genres.includes("graphic-novels") && isCollection(title, subtitle);
}

/**
 * An author's own books for "More by": not anthologies where they are one of many
 * ("Mystery Stories of the Nineteenth Century", ten authors), and books with a cover first.
 */
export function authorsOwnWorks<T extends { candidate: { authors: string[]; coverUrl: string | null } }>(
  works: T[],
  author: string,
): T[] {
  const name = author.trim().toLowerCase();
  return works
    .filter((w) => {
      const authors = w.candidate.authors.map((a) => a.trim().toLowerCase());
      return authors.length <= 3 && authors.slice(0, 2).includes(name);
    })
    .map((w, i) => ({ w, i }))
    .sort((a, b) => Number(!a.w.candidate.coverUrl) - Number(!b.w.candidate.coverUrl) || a.i - b.i)
    .map(({ w }) => w);
}

/** What the catalog calls a work somebody left without a title. */
const UNTITLED = /^_*none_*$/i;

/** An English edition will do for anybody: most books here have one, and covers fall back to it too. */
const readable = (doc: Record<string, unknown>, lang: string) => inLanguage(doc, lang) || inLanguage(doc, "eng");

/**
 * Open Library search results (/search.json) or trending lists (/trending/weekly.json, whose
 * entries are under `works`) to works with their rating, named for a reader of `lang`.
 * Translations filed as books of their own ("Carl el Mazmorrero") go.
 */
export function parseOpenLibraryWorks(json: unknown, lang = "eng"): OpenLibraryWork[] {
  const body = json as { docs?: unknown; works?: unknown } | null;
  const docs = Array.isArray(body?.docs) ? body.docs : Array.isArray(body?.works) ? body.works : [];
  return docs.flatMap((raw) => {
    const doc = raw as Record<string, unknown>;
    const [candidate] = parseOpenLibrary({ docs: [doc] }, lang);
    if (!candidate?.openLibraryId || !WORK_ID.test(candidate.openLibraryId)) return [];
    const { own, title: named } = titlesOf(doc, lang);
    if (UNTITLED.test(own) || !readable(doc, lang)) return [];
    const genres = genresFromSubjects(doc.subject);
    if (isOddEdition(own, candidate.subtitle, genres)) return [];
    // One odd edition doesn't make the book one: "El Principito / The Little Prince".
    const title = isOddEdition(named, null, genres) ? own : named;
    return [
      {
        candidate: { ...candidate, title, subtitle: workSubtitle(doc, title, lang) },
        rating: openLibraryRating(doc),
        wantToRead: count(doc.want_to_read_count),
        genres,
      },
    ];
  });
}

// ---------------------------------------------------------------------------
// Google Books
// ---------------------------------------------------------------------------

export interface GoogleRating extends OutsideRating {
  /** The book's Google Books page; Google asks apps to link back next to its data. */
  url: string | null;
}

export function parseGoogleRating(json: unknown): GoogleRating | null {
  const items = (json as { items?: unknown[] } | null)?.items;
  if (!Array.isArray(items)) return null;
  for (const item of items) {
    const v = ((item as { volumeInfo?: Record<string, unknown> }).volumeInfo ?? {}) as Record<string, unknown>;
    const average = typeof v.averageRating === "number" ? v.averageRating : null;
    const n = count(v.ratingsCount);
    if (average === null || n === null || n < 1 || average <= 0 || average > 5) continue;
    const link =
      typeof v.infoLink === "string" && /^https?:\/\//.test(v.infoLink) ? v.infoLink.replace(/^http:/, "https:") : null;
    return { average: Math.round(average * 10) / 10, count: n, source: "Google Books", url: link };
  }
  return null;
}

// ---------------------------------------------------------------------------
// Ranking and wording
// ---------------------------------------------------------------------------

export const stars = (rating10: number) => `${(rating10 / 2).toFixed(rating10 % 2 ? 1 : 0)}★`;

/** "Maya", "Maya and Sam", "Maya, Sam and 2 others". */
export const lovedBy = (people: { displayName: string }[]): string =>
  listedShort(people.map((p) => firstName(p.displayName)), { most: 2, rest: "others" });

/** "Maya rated it 4.5★", "Maya and Sam loved this", "Maya, Sam and 2 others loved this". */
export function friendsReason(people: { displayName: string; rating: number }[]): string {
  if (people.length === 0) return "Loved by your friends";
  if (people.length === 1) return `${lovedBy(people)} rated it ${stars(people[0].rating)}`;
  return `${lovedBy(people)} loved this`;
}

/**
 * Removes what the reader has or dismissed, repeats across rows (first row wins), and
 * authors they've turned down twice or more.
 */
export function filterSuggestions(
  items: Suggestion[],
  known: Set<string>,
  mutedAuthors: Set<string>,
  seen: Set<string>,
): Suggestion[] {
  return items.filter((s) => {
    const keys = keysFor(s.candidate.openLibraryId, s.candidate.title, s.candidate.authors);
    if (keys.some((k) => known.has(k) || seen.has(k))) return false;
    const author = (s.candidate.authors[0] ?? "").toLowerCase();
    if (author && mutedAuthors.has(author)) return false;
    keys.forEach((k) => seen.add(k));
    return true;
  });
}

/** Authors the reader said "Not for me" to at least twice. */
export function mutedAuthors(dismissals: { authors: string[] }[]): Set<string> {
  const counts = new Map<string, number>();
  for (const d of dismissals) {
    const a = (d.authors[0] ?? "").toLowerCase().trim();
    if (a) counts.set(a, (counts.get(a) ?? 0) + 1);
  }
  return new Set([...counts].filter(([, n]) => n >= 2).map(([a]) => a));
}

/** Better-rated, more-read books first, without letting a 5.0 from 11 votes win. */
export function bayesianScore(r: OutsideRating | null, wantToRead: number | null = null): number {
  const prior = 3.8;
  const weight = 50;
  const base = r ? (r.average * r.count + prior * weight) / (r.count + weight) : prior - 0.3;
  return base + Math.log10(1 + (wantToRead ?? 0)) * 0.05;
}

// ---------------------------------------------------------------------------
// Series
// ---------------------------------------------------------------------------

const WORD_NUMBERS: Record<string, number> = {
  one: 1,
  two: 2,
  three: 3,
  four: 4,
  five: 5,
  six: 6,
  seven: 7,
  eight: 8,
  nine: 9,
  ten: 10,
  first: 1,
  second: 2,
  third: 3,
  fourth: 4,
  fifth: 5,
  sixth: 6,
  seventh: 7,
  eighth: 8,
  ninth: 9,
  tenth: 10,
};

export interface SeriesHint {
  name: string | null;
  position: number;
}

/**
 * Series and number from a title or subtitle, when they say so:
 * "Words of Radiance (The Stormlight Archive, #2)", "The Stormlight Archive, Book 2",
 * "Book Two of the Wheel of Time", "Mistborn #3", "Volume 4".
 */
export function seriesHint(title: string, subtitle: string | null = null): SeriesHint | null {
  for (const text of [title, subtitle ?? ""]) {
    if (!text) continue;
    let m = /\(([^()]+?),?\s*#\s*(\d{1,3})(?:\.\d+)?\)/.exec(text);
    if (m) return { name: m[1].trim(), position: Number(m[2]) };
    m = /(?:^|[,:(]\s*)([^,:()]+?),?\s+(?:book|volume|vol\.?|part)\s+(\d{1,3}|[a-z]+)\b/i.exec(text);
    if (m) {
      const n = /^\d+$/.test(m[2]) ? Number(m[2]) : WORD_NUMBERS[m[2].toLowerCase()];
      if (n) return { name: m[1].trim() || null, position: n };
    }
    m = /\b(?:book|volume|vol\.?|part)\s+(\d{1,3}|[a-z]+)\s+(?:of|in)\s+(?:the\s+)?([^,:()]+)/i.exec(text);
    if (m) {
      const n = /^\d+$/.test(m[1]) ? Number(m[1]) : WORD_NUMBERS[m[1].toLowerCase()];
      if (n) return { name: m[2].trim() || null, position: n };
    }
    m = /^([^#]+?)\s+#\s*(\d{1,3})\b/.exec(text);
    if (m) return { name: m[1].trim(), position: Number(m[2]) };
  }
  return null;
}

/** "The Stormlight Archive Series" -> "stormlightarchive", for matching series names. */
export function seriesKey(name: string): string {
  return name
    .toLowerCase()
    .replace(/^(the|a|an)\s+/, "")
    .replace(/\b(series|saga|trilogy|cycle|chronicles?|sequence|duology|quartet)\b/g, "")
    .replace(/[^\p{L}\p{N}]+/gu, "");
}

/**
 * What to look for in the catalog's `series_name` (ilike) to find a series however it's written
 * ("Red Rising", "Red Rising Saga", either apostrophe). It finds too much: seriesKey decides.
 */
export function seriesLike(name: string): string {
  const core = name
    .replace(/^(the|a|an)\s+/i, "")
    .replace(/\s+(series|saga|trilogy|cycle|chronicles?|sequence|duology|quartet)$/i, "")
    .replace(/[%_\\]/g, "")
    .replace(/['’‘ʼ]/g, "_");
  return `%${core}%`;
}

/**
 * True for a later book in a series the reader hasn't reached: book 3 when they haven't
 * read book 2. `progress` maps seriesKey -> the highest position they've finished or started.
 */
export function skipsAhead(hint: SeriesHint | null, progress: Map<string, number>): boolean {
  if (!hint || hint.position <= 1) return false;
  const reached = hint.name ? progress.get(seriesKey(hint.name)) : undefined;
  return reached === undefined || reached < hint.position - 1;
}

// ---------------------------------------------------------------------------
// Variety, filters and friends
// ---------------------------------------------------------------------------

/** At most `max` books by one author in a row, keeping order. */
export function capPerAuthor(items: Suggestion[], max = 2): Suggestion[] {
  const counts = new Map<string, number>();
  return items.filter((s) => {
    const a = (s.candidate.authors[0] ?? "").toLowerCase();
    if (!a) return true;
    const n = (counts.get(a) ?? 0) + 1;
    counts.set(a, n);
    return n <= max;
  });
}

/** A repeatable random number source from a string (the reader and the day). */
export function seededRandom(seed: string): () => number {
  let h = 1779033703 ^ seed.length;
  for (let i = 0; i < seed.length; i++) {
    h = Math.imul(h ^ seed.charCodeAt(i), 3432918353);
    h = (h << 13) | (h >>> 19);
  }
  return () => {
    h = Math.imul(h ^ (h >>> 16), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    h ^= h >>> 16;
    return (h >>> 0) / 4294967296;
  };
}

/**
 * Mixes a best-first list a little, differently each day: an item moves at most a few
 * places, so the best stay near the front but the row doesn't look the same every visit.
 */
export function dailyMix<T>(items: T[], seed: string, spread = 6): T[] {
  const rnd = seededRandom(seed);
  return items
    .map((item, i) => ({ item, at: i + rnd() * spread }))
    .sort((a, b) => a.at - b.at)
    .map((x) => x.item);
}

export const LENGTHS = {
  short: { label: "Short", note: "under 250 pages", test: (p: number) => p < 250 },
  medium: { label: "Medium", note: "250 to 450 pages", test: (p: number) => p >= 250 && p < 450 },
  long: { label: "Long", note: "450+ pages", test: (p: number) => p >= 450 },
} as const;
export type LengthFilter = keyof typeof LENGTHS;

export interface DiscoverFilters {
  genre?: string | null;
  length?: LengthFilter | null;
}

/** Keeps books that match the chosen genre and length. Unknown genre or length doesn't match. */
export function matchesFilters(s: Suggestion, f: DiscoverFilters): boolean {
  if (f.genre && !s.genres.includes(f.genre)) return false;
  if (f.length) {
    const pages = s.pages ?? s.candidate.pageCount;
    if (!pages || !LENGTHS[f.length].test(pages)) return false;
  }
  return true;
}

/** The reader's "Tune your picks" limits: genres to avoid and a length cap. */
export function withinTaste(s: Suggestion, avoid: string[], maxPages: number | null): boolean {
  if (s.genres.some((g) => avoid.includes(g))) return false;
  const pages = s.pages ?? s.candidate.pageCount;
  return !(maxPages && pages && pages > maxPages);
}

/** "Maya", "Maya and Sam", "Maya, Sam and 1 more" */
export const socialNames = (people: { display_name: string }[]): string => listedShort(people.map((p) => firstName(p.display_name)), { most: 2 });

/** "Sam wants to read this too", "Maya loved it", or both. */
export function socialLine(
  wants: { display_name: string }[],
  loved: { display_name: string; rating?: number }[],
): string | null {
  const parts: string[] = [];
  if (loved.length)
    parts.push(
      loved.length === 1 && loved[0].rating
        ? `${firstName(loved[0].display_name)} rated it ${stars(loved[0].rating)}`
        : `${socialNames(loved)} loved it`,
    );
  if (wants.length) parts.push(`${socialNames(wants)} ${wants.length === 1 ? "wants" : "want"} to read it`);
  return parts.length ? parts.join(" · ") : null;
}

// ---------------------------------------------------------------------------
// Learning from what the reader turned down
// ---------------------------------------------------------------------------

export interface LearnedLimits {
  /** Genres the reader keeps turning down: kept out of rows from outside sources. */
  avoid: string[];
  /** From "Too long": nothing longer than this. */
  maxPages: number | null;
}

/**
 * What a reader's shelf and "Not for me" answers say they don't want. A genre is avoided
 * once it has two or more strikes (a DNF, a rating of 2★ or less, or "Not my kind of book")
 * and more strikes than books in it they finished and liked. Genres the reader picked in
 * "Tune your picks" are never avoided. An unrated finished book counts as a mild like.
 */
export function learnedLimits(
  shelf: { status: string; rating: number | null; genres: string[] }[],
  dismissals: { reason?: string | null; genres?: string[] | null; pages?: number | null }[],
  chosen: string[],
): LearnedLimits {
  const strikes = new Map<string, number>();
  const likes = new Map<string, number>();
  const add = (m: Map<string, number>, gs: string[], n: number) => {
    for (const g of new Set(gs)) m.set(g, (m.get(g) ?? 0) + n);
  };
  for (const e of shelf) {
    if (e.status === "did_not_finish" || (e.rating !== null && e.rating <= 4)) add(strikes, e.genres, 1);
    else if (e.status === "finished" || e.status === "reading") {
      if (e.rating === null || e.rating >= 6) add(likes, e.genres, e.rating !== null && e.rating >= 8 ? 2 : 1);
    }
  }
  for (const d of dismissals) if (d.reason === "genre") add(strikes, d.genres ?? [], 1);

  const avoid = [...strikes]
    .filter(([g, n]) => n >= 2 && n > (likes.get(g) ?? 0) && !chosen.includes(g))
    .map(([g]) => g)
    .sort();
  const lengths = dismissals
    .filter((d) => d.reason === "length" && typeof d.pages === "number" && d.pages >= 100)
    .map((d) => (d.pages as number) - 1);
  return { avoid, maxPages: lengths.length ? Math.min(...lengths) : null };
}

/** Said after "Not for me", next to Undo: what Discover will do about it. In step with DismissChoice.note on the iPhone. */
export function dismissedNote(d: { later: boolean; reason: "genre" | "length" | "author" | null; pages?: number | null; author?: string | null }): string {
  if (d.later) return "Hidden for a month.";
  if (d.reason === "genre") return "Fewer books like this from now on.";
  if (d.reason === "length" && d.pages) return `Under ${d.pages} pages from now on.`;
  if (d.reason === "author" && d.author) return `Nothing more by ${d.author}.`;
  return "It won't be suggested again.";
}

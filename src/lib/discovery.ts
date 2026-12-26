import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { authorKey, isOpenLibraryAuthorKey } from "@/domain/author-search";
import type { BookCandidate } from "@/domain/book-search";
import {
  bayesianScore,
  capPerAuthor,
  dailyMix,
  filterSuggestions,
  friendsReason,
  keysFor,
  matchesFilters,
  matchKey,
  mutedAuthors,
  OPEN_LIBRARY_DISCOVER_FIELDS,
  openLibraryRating,
  parseGoogleRating,
  isOddEdition,
  authorsOwnWorks,
  parseOpenLibraryWorks,
  seriesHint,
  seriesKey,
  skipsAhead,
  socialLine,
  withinTaste,
  learnedLimits,
  type DiscoverFilters,
  type GoogleRating,
  type OpenLibraryWork,
  type OutsideRating,
  type Suggestion,
  type SuggestionRow,
} from "@/domain/discovery";
import { genre, genresFromSubjects, slugsForGenres } from "@/domain/genres";
import { bookKey } from "@/domain/search";
import {
  parseSimilarWorks,
  searchSubjects,
  seriesFromEditions,
  bestBlend,
  closestSeed,
  sharedNote,
  shortTitle,
  similarBooks,
  similarQuery,
  similarReason,
  subjectProfile,
  titleList,
  type SubjectProfile,
} from "@/domain/similar";
import { saveToCatalog } from "@/lib/catalog-writes";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";
import { loadPicks, schedulePicks, weeklyPicksOn } from "@/lib/picks";
import { OPEN_ROUND_COLUMNS } from "@/lib/reads";

const TIMEOUT_MS = 5000;
const DAY = 86_400;
const MONTH = 30 * DAY;
/** Enough for "See all" to be worth opening; a row shows 8 before it. */
const ROW_SIZE = 20;

async function getJson(url: string, revalidate = DAY): Promise<unknown> {
  if (new URL(url).host === "openlibrary.org") return openLibraryJson(url, { timeoutMs: TIMEOUT_MS, revalidate });
  const res = await fetch(url, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
    next: { revalidate },
  });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

/** Never let one slow or failing source take a row (or the page) down with it. */
export async function quietly<T>(work: PromiseLike<T>, fallback: T, what: string): Promise<T> {
  try {
    return await work;
  } catch (error) {
    console.warn(`Discover: ${what} failed`, error);
    return fallback;
  }
}

function searchUrl(q: string, opts: { sort?: string; limit?: number; fields?: string } = {}) {
  const params = new URLSearchParams({
    q,
    fields: opts.fields ?? OPEN_LIBRARY_DISCOVER_FIELDS,
    limit: String(opts.limit ?? 30),
    lang: "en",
  });
  if (opts.sort) params.set("sort", opts.sort);
  return `https://openlibrary.org/search.json?${params}`;
}

// ---------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------

interface CatalogBook {
  id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
  subjects: string[];
  subjects_checked_at: string | null;
  series_name: string | null;
  series_position: number | string | null;
  series_count: number | null;
}

const CATALOG_COLUMNS =
  "id, title, authors, cover_url, page_count, isbn13, open_library_id, subjects, subjects_checked_at, series_name, series_position, series_count";

interface LovedRow {
  match_key: string;
  book_id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
  subjects: string[] | null;
  lovers: { username: string; display_name: string; avatar_url: string | null; rating: number }[];
  average_rating: number | string | null;
  moods: string[];
}

interface ClubWantRow {
  match_key: string;
  book_id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
  club_name: string;
  wanted_count: number;
}

interface PeopleSignal {
  match_key: string;
  title_key: string;
  wants: { username: string; display_name: string }[];
  loved: { username: string; display_name: string; rating: number }[];
}

export interface ShelfRow {
  id: string;
  status: string;
  rating: number | null;
  moods: string[] | null;
  reviewed_at: string | null;
  updated_at: string;
  book: CatalogBook;
}

export interface Taste {
  genres: string[];
  avoidGenres: string[];
  maxPages: number | null;
  loved: BookCandidate[];
}

export const EMPTY_TASTE: Taste = { genres: [], avoidGenres: [], maxPages: null, loved: [] };

const catalogCandidate = (b: {
  title: string;
  authors: string[];
  cover_url: string | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
}): BookCandidate => ({
  title: b.title,
  subtitle: null,
  authors: b.authors,
  coverUrl: b.cover_url,
  publishedYear: null,
  pageCount: b.page_count,
  isbn13: b.isbn13,
  openLibraryId: b.open_library_id,
  googleBooksId: null,
});

const fromWork = (w: OpenLibraryWork, reason: string): Suggestion => ({
  key: matchKey(w.candidate.openLibraryId, w.candidate.title, w.candidate.authors),
  bookId: null,
  candidate: w.candidate,
  reason,
  people: [],
  rating: w.rating,
  pages: w.candidate.pageCount,
  moods: [],
  genres: w.genres,
  social: null,
});

/** Open Library's weekly trending list. Refreshed every few hours. */
async function trending(): Promise<OpenLibraryWork[]> {
  const works = parseOpenLibraryWorks(await getJson("https://openlibrary.org/trending/weekly.json?limit=60", 6 * 3600));
  // Trending entries don't carry ratings or subjects; fill them in with one search.
  return fillFacts(works);
}

/** Adds Open Library ratings and genres to works that lack them, in one search call. */
async function fillFacts(works: OpenLibraryWork[]): Promise<OpenLibraryWork[]> {
  const missing = works.filter((w) => (!w.rating || w.genres.length === 0) && w.candidate.openLibraryId).slice(0, 60);
  if (missing.length === 0) return works;
  const q = `key:(${missing.map((w) => `/works/${w.candidate.openLibraryId}`).join(" OR ")})`;
  const json = await quietly(
    getJson(
      searchUrl(q, { limit: missing.length, fields: "key,ratings_average,ratings_count,want_to_read_count,subject" }),
    ),
    null,
    "ratings lookup",
  );
  const docs = ((json as { docs?: Record<string, unknown>[] } | null)?.docs ?? []) as Record<string, unknown>[];
  const byKey = new Map(docs.map((d) => [String(d.key ?? "").replace(/^\/works\//, ""), d]));
  return works.map((w) => {
    const d = w.candidate.openLibraryId ? byKey.get(w.candidate.openLibraryId) : undefined;
    if (!d) return w;
    return {
      ...w,
      rating: w.rating ?? openLibraryRating(d),
      wantToRead: w.wantToRead ?? (typeof d.want_to_read_count === "number" ? d.want_to_read_count : null),
      genres: w.genres.length ? w.genres : genresFromSubjects(d.subject),
    };
  });
}

/** Well-rated books in one genre, best first. */
async function bestInGenre(slug: string): Promise<OpenLibraryWork[]> {
  const g = genre(slug);
  if (!g) return [];
  const works = parseOpenLibraryWorks(
    await getJson(searchUrl(`subject:"${g.subject}"`, { sort: "rating", limit: 50 })),
  );
  return works
    .map((w) => ({ ...w, genres: w.genres.includes(slug) ? w.genres : [slug, ...w.genres] }))
    .sort((a, b) => bayesianScore(b.rating, b.wantToRead) - bayesianScore(a.rating, a.wantToRead));
}

/** An author's best-rated books. */
async function byAuthor(author: string): Promise<OpenLibraryWork[]> {
  const works = parseOpenLibraryWorks(
    await getJson(searchUrl(`author:"${author.replace(/"/g, "")}"`, { sort: "rating", limit: 30 })),
  );
  return authorsOwnWorks(
    works.sort((a, b) => bayesianScore(b.rating, b.wantToRead) - bayesianScore(a.rating, a.wantToRead)),
    author,
  );
}

/**
 * An author's books for their page, most read first. With the catalog's id for the author the
 * list is exactly theirs; by name alone, books where they are a minor name are left out. One
 * title is listed once (the catalog often has the same book as several works). Throws when
 * Open Library doesn't answer.
 */
export async function worksByAuthor(name: string, openLibraryKey?: string | null, limit = 40): Promise<BookCandidate[]> {
  const byKey = isOpenLibraryAuthorKey(openLibraryKey);
  const q = byKey ? `author_key:${openLibraryKey}` : `author:"${name.replace(/"/g, "")}"`;
  const works = parseOpenLibraryWorks(await getJson(searchUrl(q, { sort: "readinglog", limit: 60 })));
  const who = authorKey(name);
  const seen = new Set<string>();
  return works
    .map((w) => w.candidate)
    .filter((c) => c.authors.length <= 3 && (byKey || c.authors.slice(0, 2).some((a) => authorKey(a) === who)))
    .filter((c) => {
      const title = bookKey(c.title);
      return seen.has(title) ? false : (seen.add(title), true);
    })
    .map((c, i) => ({ c, i }))
    .sort((a, b) => Number(!a.c.coverUrl) - Number(!b.c.coverUrl) || a.i - b.i)
    .slice(0, limit)
    .map(({ c }) => c);
}

/** Looks up genres for a book (catalog row or Open Library work) and saves them on the catalog row, once. */
async function genresFor(
  supabase: SupabaseClient,
  book: {
    id?: string;
    title: string;
    authors: string[];
    open_library_id: string | null;
    subjects?: string[];
    subjects_checked_at?: string | null;
  },
): Promise<string[]> {
  if (book.subjects?.length || book.subjects_checked_at) return book.subjects ?? [];
  const q = book.open_library_id
    ? `key:/works/${book.open_library_id}`
    : `title:"${book.title.replace(/"/g, "")}"${book.authors[0] ? ` author:"${book.authors[0].replace(/"/g, "")}"` : ""}`;
  const json = await getJson(searchUrl(q, { limit: 1, fields: "key,subject" }));
  const subjects = genresFromSubjects((json as { docs?: { subject?: unknown }[] }).docs?.[0]?.subject);
  if (book.id) await saveToCatalog("set_book_subjects", { p_book: book.id, p_subjects: subjects });
  return subjects;
}

/** The next book in a series, from the catalog first, then Open Library by title. */
async function nextInSeries(
  supabase: SupabaseClient,
  name: string,
  position: number,
  author: string | null,
): Promise<Suggestion | null> {
  const { data } = await supabase
    .from("books")
    .select(CATALOG_COLUMNS)
    .ilike("series_name", name.replace(/[%_]/g, ""))
    .eq("series_position", position)
    .order("cover_url", { ascending: true, nullsFirst: false })
    .limit(1);
  const row = (data as CatalogBook[] | null)?.[0];
  if (row) {
    return {
      key: matchKey(row.open_library_id, row.title, row.authors),
      bookId: row.id,
      candidate: catalogCandidate(row),
      reason: `Book ${position} of ${name}`,
      people: [],
      rating: null,
      pages: row.page_count,
      moods: [],
      genres: row.subjects ?? [],
      social: null,
    };
  }
  // Open Library titles sometimes carry the number ("… (Series, #2)"); trust only a match.
  const works = await quietly(
    getJson(
      searchUrl(`"${name.replace(/"/g, "")}"${author ? ` author:"${author.replace(/"/g, "")}"` : ""}`, { limit: 20 }),
    ).then(parseOpenLibraryWorks),
    [] as OpenLibraryWork[],
    "series search",
  );
  const hit = works.find((w) => {
    const h = seriesHint(w.candidate.title, w.candidate.subtitle);
    return h && h.position === position && (!h.name || seriesKey(h.name) === seriesKey(name));
  });
  return hit ? { ...fromWork(hit, `Book ${position} of ${name}`) } : null;
}

export interface DiscoverOptions {
  /** Home's card only needs a few picks, so it skips the slower rows. */
  quick?: boolean;
  filters?: DiscoverFilters;
}

const today = () => new Date().toISOString().slice(0, 10);

/** What every row needs to know about the reader: their shelf, dismissals, taste, series and people. */
export async function readerContext(supabase: SupabaseClient, userId: string) {
  const [signals, shelf, dismissals, tuned, favorites] = await Promise.all([
    quietly(
      supabase.rpc("people_signals").then(({ data, error }) => {
        if (error) throw error;
        return (data ?? []) as PeopleSignal[];
      }),
      [] as PeopleSignal[],
      "people_signals",
    ),
    supabase
      .from("user_books")
      .select(`id, rating, status, moods, reviewed_at, updated_at, book:shown_book!inner(${CATALOG_COLUMNS})`)
      .eq("user_id", userId)
      .then(({ data }) => (data ?? []) as unknown as ShelfRow[]),
    supabase
      .from("discovery_dismissals")
      .select("item_key, title, authors, until, reason, genres, pages, created_at")
      .eq("user_id", userId)
      .then(({ data }) => (data ?? []) as Dismissal[]),
    loadTaste(supabase, userId),
    loadFavorites(supabase, userId),
  ]);
  // Somebody who told their profile what they like needn't say it again in Tune your picks.
  const taste: Taste = tuned.genres.length > 0 ? tuned : { ...tuned, genres: favorites.genres.filter((g) => !tuned.avoidGenres.includes(g)) };

  const now = new Date().toISOString();
  const known = new Set<string>(dismissals.filter((d) => !d.until || d.until > now).map((d) => d.item_key));
  for (const e of shelf) keysFor(e.book.open_library_id, e.book.title, e.book.authors).forEach((k) => known.add(k));
  for (const b of favorites.books) keysFor(b.open_library_id, b.title, b.authors).forEach((k) => known.add(k));
  // "Not now" is about one book, so only "Not interested" counts toward muting an author.
  const never = dismissals.filter((d) => !d.until);
  const muted = mutedAuthors(never);
  // "Not this author" mutes them straight away.
  for (const d of never) if (d.reason === "author" && d.authors[0]) muted.add(d.authors[0].toLowerCase().trim());
  const seen = new Set<string>();

  // What the reader turned down: low ratings, books they gave up on, "Not my kind of book"
  // and "Too long". Genres they keep turning down stay out of the outside rows.
  const learned = learnedLimits(
    shelf.map((e) => ({ status: e.status, rating: e.rating, genres: e.book.subjects ?? [] })),
    never,
    taste.genres,
  );
  const disliked = shelf
    .filter((e) => e.status === "did_not_finish" || (e.rating !== null && e.rating <= 4))
    .sort((a, b) => b.updated_at.localeCompare(a.updated_at));

  // How far the reader has got in each series (finished or reading).
  const seriesProgress = new Map<string, number>();
  const seriesInfo = new Map<string, { name: string; author: string | null; count: number | null; reading: boolean }>();
  for (const e of shelf) {
    if (e.status !== "finished" && e.status !== "reading") continue;
    const b = e.book;
    const pos = b.series_position == null ? null : Number(b.series_position);
    const hint = b.series_name && pos ? { name: b.series_name, position: pos } : seriesHint(b.title);
    if (!hint?.name) continue;
    const k = seriesKey(hint.name);
    if ((seriesProgress.get(k) ?? 0) < hint.position) {
      seriesProgress.set(k, hint.position);
      seriesInfo.set(k, {
        name: hint.name,
        author: b.authors[0] ?? null,
        count: b.series_count,
        reading: e.status === "reading",
      });
    }
  }

  // Friends and clubmates on every card.
  const signalByKey = new Map<string, PeopleSignal>();
  for (const s of signals) {
    signalByKey.set(s.match_key, s);
    if (s.title_key) signalByKey.set(s.title_key, s);
  }
  const annotate = (s: Suggestion): Suggestion => {
    if (s.social) return s;
    const sig = keysFor(s.candidate.openLibraryId, s.candidate.title, s.candidate.authors)
      .map((k) => signalByKey.get(k))
      .find(Boolean);
    if (!sig) return s;
    // The friends row already names who loved it.
    const lovedOthers = s.people.length ? [] : sig.loved;
    return { ...s, social: socialLine(sig.wants, lovedOthers) };
  };

  return {
    shelf,
    known,
    muted,
    seen,
    taste,
    favorites: favorites.books,
    learned,
    disliked,
    dismissals,
    seriesProgress,
    seriesInfo,
    signalByKey,
    annotate,
  };
}

interface Dismissal {
  item_key: string;
  title: string | null;
  authors: string[];
  until: string | null;
  reason: "genre" | "length" | "author" | null;
  genres: string[] | null;
  pages: number | null;
  created_at: string;
}

type ReaderContext = Awaited<ReturnType<typeof readerContext>>;

// ---------------------------------------------------------------------------
// Similar books: shared specific subjects, not one broad genre
// ---------------------------------------------------------------------------

export interface SeedBook {
  title: string;
  authors: string[];
  open_library_id: string | null;
}

export const minLength = (a: number | null, b: number | null) => (a && b ? Math.min(a, b) : (a ?? b));

const WORK_ID = /^OL\d+W$/;

/** A book's raw Open Library subjects (for its specific ones), cached for a month. */
async function rawSubjects(book: SeedBook): Promise<string[]> {
  const q =
    book.open_library_id && WORK_ID.test(book.open_library_id)
      ? `key:/works/${book.open_library_id}`
      : `title:"${book.title.replace(/"/g, "")}"${book.authors[0] ? ` author:"${book.authors[0].replace(/"/g, "")}"` : ""}`;
  const json = await getJson(searchUrl(q, { limit: 1, fields: "key,subject" }), MONTH);
  const doc = (json as { docs?: { key?: unknown; subject?: unknown }[] }).docs?.[0];
  return Array.isArray(doc?.subject) ? doc.subject.filter((x): x is string => typeof x === "string") : [];
}

/** The series and number Open Library's editions give a work, cached for a month. */
async function editionSeries(workId: string) {
  return seriesFromEditions(await getJson(`https://openlibrary.org/works/${workId}/editions.json?limit=30`, MONTH));
}

/** How many of the best matches get their series checked (one Open Library call each, cached). */
const SERIES_CHECKS = 12;

/** A seed book with what it's about. */
interface ProfiledSeed {
  book: SeedBook;
  profile: SubjectProfile;
}

async function profiled(book: SeedBook): Promise<ProfiledSeed> {
  return { book, profile: subjectProfile(await quietly(rawSubjects(book), [] as string[], "subjects")) };
}

/**
 * Books that share the specific things the seeds are about: one book ("More like this"),
 * or what several favourites have in common. Null when Open Library knows too little.
 * `genre` keeps only books in that genre.
 */
async function similarToSeeds(
  seeds: ProfiledSeed[],
  ctx: Pick<ReaderContext, "seriesProgress">,
  dislikedSubjects: Set<string>,
  genreSlug: string | null = null,
): Promise<{ items: Suggestion[]; note: string; seeds: string[] } | null> {
  const blend = bestBlend(seeds.map((s) => s.profile));
  if (!blend) return null;
  const { profile } = blend;
  const usable = blend.members.map((i) => seeds[i]);
  // What the seeds themselves are about never counts against a match.
  const own = new Set(usable.flatMap((s) => s.profile.specific));
  const disliked = new Set([...dislikedSubjects].filter((s) => !own.has(s)));
  const json = await getJson(searchUrl(similarQuery(searchSubjects(profile), profile.fiction), { limit: 100 }));
  const exclude = new Set(
    seeds.map((s) => s.book.open_library_id).filter((id): id is string => !!id && WORK_ID.test(id)),
  );
  const matches = similarBooks(profile, parseSimilarWorks(json), { exclude, disliked })
    .filter((m) => !genreSlug || m.work.genres.includes(genreSlug))
    .slice(0, 24);

  // Later books in a series whose earlier ones the reader hasn't read: Open Library's
  // editions say "The Expanse, Book 5" even when the title doesn't.
  const series = await Promise.all(
    matches.map((m, i) =>
      i < SERIES_CHECKS && m.work.candidate.openLibraryId
        ? quietly(editionSeries(m.work.candidate.openLibraryId), null, "edition series")
        : Promise.resolve(null),
    ),
  );
  const kept = matches.filter((_, i) => {
    const s = series[i];
    if (!s || s.position <= 1) return true;
    const reached = ctx.seriesProgress.get(seriesKey(s.name));
    return reached !== undefined && reached >= s.position - 1;
  });
  if (kept.length < 3) return null;

  // Each card says which favourite it's like; the note names what most of the row shares.
  const used = new Map<string, number>();
  const items = kept.map((m) => {
    const near = usable.length === 1 ? { seed: usable[0], shared: m.shared } : closestSeed(m.shared, usable);
    const title = near?.seed.book.title ?? usable[0].book.title;
    used.set(title, (used.get(title) ?? 0) + 1);
    return fromWork(m.work, similarReason(near?.shared.length ? near.shared : m.shared, title));
  });
  const counts = new Map<string, number>();
  for (const m of kept.slice(0, 12)) for (const s of m.shared) counts.set(s, (counts.get(s) ?? 0) + 1);
  const common = [...counts].sort((a, b) => b[1] - a[1]).map(([s]) => s);
  return {
    items,
    note: sharedNote(common),
    seeds: [...used].sort((a, b) => b[1] - a[1]).map(([t]) => t),
  };
}

/**
 * The books that say what a reader loves: rated 4★ or more, picked in "Tune your picks", or on
 * their Top 8. Readers who don't rate get their finished books instead.
 */
export function favouriteBooks({ shelf, taste, favorites }: Pick<ReaderContext, "shelf" | "taste" | "favorites">): SeedBook[] {
  const lovedBooks: SeedBook[] = [
    ...shelf
      .filter((e) => (e.rating ?? 0) >= 8)
      .sort(
        (a, b) =>
          (b.rating ?? 0) - (a.rating ?? 0) ||
          (b.reviewed_at ?? b.updated_at).localeCompare(a.reviewed_at ?? a.updated_at),
      )
      .slice(0, 10)
      .map((e) => e.book),
    ...taste.loved.map((c) => ({ title: c.title, authors: c.authors, open_library_id: c.openLibraryId })),
    ...favorites.filter((f) => !shelf.some((e) => e.book.id === f.id && (e.rating ?? 0) >= 8)),
  ];
  if (lovedBooks.length >= 2) return lovedBooks;
  return [
    ...lovedBooks,
    ...shelf
      .filter((e) => e.status === "finished" && (e.rating === null || e.rating >= 6))
      .sort((a, b) => b.updated_at.localeCompare(a.updated_at))
      .slice(0, 6)
      .map((e) => e.book),
  ];
}

/** What several books are about, in one Open Library search (cached for a month), by work id. */
export async function subjectsByWork(books: SeedBook[]): Promise<Map<string, SubjectProfile>> {
  const ids = [...new Set(books.map((b) => b.open_library_id).filter((id): id is string => !!id && WORK_ID.test(id)))].sort();
  if (ids.length === 0) return new Map();
  const q = `key:(${ids.map((id) => `/works/${id}`).join(" OR ")})`;
  const json = await quietly(getJson(searchUrl(q, { limit: ids.length, fields: "key,subject" }), MONTH), null, "subjects");
  const docs = (json as { docs?: { key?: unknown; subject?: unknown }[] } | null)?.docs ?? [];
  return new Map(docs.map((d) => [String(d.key ?? "").replace(/^\/works\//, ""), subjectProfile(d.subject)]));
}

/** "More like this" for one book. */
async function similarTo(
  seed: SeedBook,
  ctx: Pick<ReaderContext, "seriesProgress">,
  dislikedSubjects: Set<string>,
): Promise<{ items: Suggestion[]; note: string } | null> {
  return similarToSeeds([await profiled(seed)], ctx, dislikedSubjects);
}

/** Specific subjects of the books the reader liked least lately, so matches on them sink. */
async function dislikedSubjectsFor(ctx: Pick<ReaderContext, "disliked">): Promise<Set<string>> {
  const out = new Set<string>();
  const books = ctx.disliked.slice(0, 2).map((e) => e.book);
  const lists = await Promise.all(books.map((b) => quietly(rawSubjects(b), [] as string[], "disliked subjects")));
  for (const list of lists) for (const s of subjectProfile(list).specific) out.add(s);
  return out;
}

/** What the reader's own page says they love: their Top 8, and the favorite genres we can suggest by. */
async function loadFavorites(supabase: SupabaseClient, userId: string): Promise<{ genres: string[]; books: (SeedBook & { id: string })[] }> {
  const [profile, top] = await Promise.all([
    supabase.from("profiles").select("favorite_genres").eq("id", userId).maybeSingle<{ favorite_genres: string[] | null }>(),
    supabase.from("top_books").select("book:books(id, title, authors, open_library_id)").eq("user_id", userId).order("position"),
  ]);
  const rows = (top.data ?? []) as unknown as { book: (SeedBook & { id: string }) | null }[];
  return { genres: slugsForGenres(profile.data?.favorite_genres ?? []), books: rows.map((r) => r.book).filter((b) => !!b) };
}

/** The reader's "Tune your picks" answers. */
export async function loadTaste(supabase: SupabaseClient, userId: string): Promise<Taste> {
  const { data } = await supabase
    .from("reader_tastes")
    .select("genres, avoid_genres, max_pages, loved")
    .eq("user_id", userId)
    .maybeSingle<{ genres: string[]; avoid_genres: string[]; max_pages: number | null; loved: BookCandidate[] }>();
  if (!data) return EMPTY_TASTE;
  return {
    genres: data.genres,
    avoidGenres: data.avoid_genres,
    maxPages: data.max_pages,
    loved: Array.isArray(data.loved) ? data.loved : [],
  };
}

/**
 * The reader's suggestion rows, in order (ROW_ORDER): Claude's picks, series to continue,
 * their people's favourites, what their favourites have in common, their genres, books to
 * read with a friend, their clubs' wishlists, then what's popular. Rows with nothing to
 * show are left out. Single-book "More like this" is on each book's page (loadMoreLike).
 */
export async function loadDiscover(
  supabase: SupabaseClient,
  userId: string,
  opts: DiscoverOptions = {},
): Promise<SuggestionRow[]> {
  const rpcRows = <T>(name: string, args?: Record<string, unknown>) =>
    quietly(
      supabase.rpc(name, args).then(({ data, error }) => {
        if (error) throw error;
        return (data ?? []) as T[];
      }),
      [] as T[],
      name,
    );

  const [loved, clubs, ctx] = await Promise.all([
    rpcRows<LovedRow>("friends_loved", { p_limit: 30 }),
    opts.quick ? Promise.resolve([] as ClubWantRow[]) : rpcRows<ClubWantRow>("club_wants", { p_limit: 20 }),
    readerContext(supabase, userId),
  ]);
  const { shelf, known, muted, seen, taste, learned, seriesProgress, seriesInfo, signalByKey, annotate } = ctx;
  const seed = `${userId}|${today()}`;
  const maxPages = minLength(taste.maxPages, learned.maxPages);
  // Genres the reader keeps turning down stay out of rows from outside sources;
  // friends' and clubs' picks still show, since a person chose them.
  const outsideAvoid = [...taste.avoidGenres, ...learned.avoid];

  const tidy = (items: Suggestion[], mix = false, outside = true): Suggestion[] => {
    const allowed = items.filter(
      (s) =>
        withinTaste(s, outside ? outsideAvoid : taste.avoidGenres, maxPages) &&
        !skipsAhead(seriesHint(s.candidate.title, s.candidate.subtitle), seriesProgress) &&
        (!opts.filters || matchesFilters(s, opts.filters)),
    );
    const fresh = filterSuggestions(
      capPerAuthor(mix ? dailyMix(allowed, `${seed}|${items[0]?.reason}`) : allowed),
      known,
      muted,
      seen,
    );
    return fresh.map(annotate);
  };

  const rows: SuggestionRow[] = [];

  // 1. Continue your series.
  if (!opts.quick || seriesInfo.size > 0) {
    const nexts = await Promise.all(
      [...seriesInfo.values()]
        .filter((s) => !s.reading)
        .filter((s) => {
          const reached = seriesProgress.get(seriesKey(s.name)) ?? 0;
          return s.count === null || reached < s.count;
        })
        .slice(0, 6)
        .map((s) =>
          quietly(
            nextInSeries(supabase, s.name, (seriesProgress.get(seriesKey(s.name)) ?? 0) + 1, s.author),
            null,
            `series ${s.name}`,
          ),
        ),
    );
    pushRow(
      rows,
      "series",
      "Continue your series",
      "The next book in series you've read",
      tidy(nexts.filter((n): n is Suggestion => !!n)),
    );
  }

  // Picked for you: the reader's weekly Claude picks, made in the background (see src/lib/picks.ts).
  // Readers can switch them off (Settings → Privacy); then there is no row and nothing is made.
  const [picked, picksOn] = await Promise.all([
    quietly(loadPicks(supabase, userId), null, "picks"),
    quietly(weeklyPicksOn(supabase, userId), true, "picks setting"),
  ]);
  if (picked && picksOn) pushRow(rows, "picked", picked.title, picked.note, tidy(picked.items));
  if (picksOn && !opts.quick) schedulePicks(userId);

  // 2. Read it together: books you want to read that friends want too. Already on your shelf.
  const together: Suggestion[] = [];
  for (const e of shelf) {
    if (e.status !== "want_to_read") continue;
    const sig = keysFor(e.book.open_library_id, e.book.title, e.book.authors)
      .map((k) => signalByKey.get(k))
      .find(Boolean);
    if (!sig || sig.wants.length === 0) continue;
    together.push({
      key: matchKey(e.book.open_library_id, e.book.title, e.book.authors),
      bookId: e.book.id,
      candidate: catalogCandidate(e.book),
      reason: `You and ${socialNames(sig.wants)} both want to read this`,
      people: [],
      rating: null,
      pages: e.book.page_count,
      moods: [],
      genres: e.book.subjects ?? [],
      social: null,
      onShelf: true,
    });
  }
  const togetherItems = together.filter((s) => !opts.filters || matchesFilters(s, opts.filters));
  if (!opts.quick && togetherItems.length)
    rows.push({
      id: "together",
      title: "Read it together",
      note: "On your list and a friend's",
      items: togetherItems.slice(0, ROW_SIZE),
    });

  // 3. From your people.
  const friendItems: Suggestion[] = loved.map((r) => {
    const people = r.lovers
      .slice(0, 5)
      .map((p) => ({ username: p.username, displayName: p.display_name, avatarUrl: p.avatar_url, rating: p.rating }));
    const average = r.average_rating === null ? null : Number(r.average_rating);
    return {
      key: r.match_key,
      bookId: r.book_id,
      candidate: catalogCandidate(r),
      reason: friendsReason(people),
      people,
      rating:
        average !== null && r.lovers.length >= 2 ? { average, count: r.lovers.length, source: "Book Worms" } : null,
      pages: r.page_count,
      moods: r.moods ?? [],
      genres: r.subjects ?? [],
      social: null,
    };
  });
  pushRow(
    rows,
    "friends",
    "From your people",
    "Rated 4★ or more by friends and clubmates",
    tidy(friendItems, false, false),
  );

  // 4. Based on your favourites: what several loved books have in common (Open Library's
  // specific subjects), not one book. Single-book "More like this" lives on each book's page.
  const favourites = favouriteBooks(ctx);
  const seedsToday = await Promise.all(dailyMix(favourites, seed, opts.quick ? 3 : 6).map((f) => profiled(f)));
  const dislikedSubjects = opts.quick ? new Set<string>() : await dislikedSubjectsFor(ctx);
  if (seedsToday.length > 0) {
    const blend = await quietly(similarToSeeds(seedsToday, ctx, dislikedSubjects), null, "favorites");
    if (blend) {
      pushRow(
        rows,
        "loved",
        "Based on your favorites",
        blend.seeds.length > 1
          ? `What ${titleList(blend.seeds.slice(0, 4))} have in common`
          : `More like ${titleList(blend.seeds)}`,
        tidy(blend.items),
      );
    }
  }

  // 5. More <genre> for you: the reader's top genres (the filter's first), matched to the
  // favourites in that genre. Falls back to the genre's best-loved books.
  const favouriteGenres = new Map<string, number>();
  for (const s of seedsToday)
    for (const g of s.profile.genres) favouriteGenres.set(g, (favouriteGenres.get(g) ?? 0) + 1);
  const topGenres = [
    ...(opts.filters?.genre ? [opts.filters.genre] : []),
    ...taste.genres,
    ...[...favouriteGenres].sort((a, b) => b[1] - a[1]).map(([g]) => g),
  ].filter((g, i, all) => all.indexOf(g) === i && !outsideAvoid.includes(g) && genre(g));
  const genreSlugs = opts.quick ? [] : topGenres.slice(0, opts.filters?.genre ? 1 : 2);
  const genreRows = await Promise.all(
    genreSlugs.map(async (g) => {
      const inGenre = seedsToday.filter((s) => s.profile.genres.includes(g));
      const similar = inGenre.length
        ? await quietly(similarToSeeds(inGenre, ctx, dislikedSubjects, g), null, `genre ${g} favorites`)
        : null;
      if (similar) return similar.items;
      const label = genre(g)?.label ?? g;
      const works = await quietly(bestInGenre(g), [], `genre ${g}`);
      return works.map((w) => fromWork(w, `Well-loved ${label.toLowerCase()}`));
    }),
  );
  genreSlugs.forEach((g, i) => {
    const label = genre(g)?.label ?? g;
    pushRow(rows, "genre", `More ${label.toLowerCase()} for you`, null, tidy(genreRows[i], true));
  });

  // 6. Your clubs want these.
  const clubItems: Suggestion[] = clubs.map((c) => ({
    key: c.match_key,
    bookId: c.book_id,
    candidate: catalogCandidate(c),
    reason: `${c.wanted_count} people in ${c.club_name} want this`,
    people: [],
    rating: null,
    pages: c.page_count,
    moods: [],
    genres: [],
    social: null,
  }));
  pushRow(rows, "clubs", "Your clubs want these", "On 2 or more members' wishlists", tidy(clubItems, false, false));

  // 7. Trending.
  const trend = await quietly(trending(), [], "trending");
  pushRow(
    rows,
    "trending",
    "Popular this week",
    "What readers are adding to their lists",
    tidy(
      trend.map((w) => fromWork(w, "Trending on Open Library")),
      true,
    ),
  );

  // General rows first; rows were built in the order their data arrives.
  rows.sort((a, b) => ROW_ORDER.indexOf(a.id) - ROW_ORDER.indexOf(b.id));
  const kept = await withoutCollections(supabase, rows);
  await addOutsideRatings(kept);
  return kept;
}

const ROW_ORDER: SuggestionRow["id"][] = [
  "picked",
  "series",
  "friends",
  "loved",
  "genre",
  "together",
  "clubs",
  "trending",
];

function socialNames(list: { display_name: string }[]) {
  const n = list.map((p) => p.display_name.split(/\s+/)[0]);
  return n.length <= 2 ? n.join(" and ") : `${n[0]}, ${n[1]} and ${n.length - 2} more`;
}

/** "More like this": books about the same things, then the same author. */
export async function loadMoreLike(
  supabase: SupabaseClient,
  userId: string,
  ref: { bookId?: string | null; openLibraryId?: string | null; title: string; authors: string[] },
): Promise<SuggestionRow[]> {
  const ctx = await readerContext(supabase, userId);
  const { known, muted, seen, taste, learned, seriesProgress, annotate } = ctx;
  keysFor(ref.openLibraryId, ref.title, ref.authors).forEach((k) => known.add(k));

  let catalog: CatalogBook | null = null;
  if (ref.bookId) {
    const { data } = await supabase
      .from("books")
      .select(CATALOG_COLUMNS)
      .eq("id", ref.bookId)
      .maybeSingle<CatalogBook>();
    catalog = data;
  }
  const book = catalog ?? { title: ref.title, authors: ref.authors, open_library_id: ref.openLibraryId ?? null };
  const author = book.authors[0] ?? null;
  const name = shortTitle(book.title);
  const [similar, authorWorks] = await Promise.all([
    dislikedSubjectsFor(ctx).then((d) => quietly(similarTo(book, ctx, d), null, `similar ${book.title}`)),
    author ? quietly(byAuthor(author), [], "author") : Promise.resolve([] as OpenLibraryWork[]),
  ]);

  const maxPages = minLength(taste.maxPages, learned.maxPages);
  const avoid = [...taste.avoidGenres, ...learned.avoid];
  const tidy = (items: Suggestion[]) =>
    filterSuggestions(
      items.filter(
        (s) =>
          withinTaste(s, avoid, maxPages) &&
          !skipsAhead(seriesHint(s.candidate.title, s.candidate.subtitle), seriesProgress),
      ),
      known,
      muted,
      seen,
    ).map(annotate);
  const rows: SuggestionRow[] = [];
  if (similar) {
    pushRow(rows, "more", `More like ${name}`, similar.note, tidy(capPerAuthor(similar.items)));
  } else {
    // Open Library knows too little about this book: the best of its genre instead.
    const genres = await quietly(genresFor(supabase, book), [], "subjects");
    const g = genres.find((x) => !avoid.includes(x));
    if (g) {
      const label = genre(g)?.label ?? g;
      const works = await quietly(bestInGenre(g), [], `genre ${g}`);
      pushRow(
        rows,
        "more",
        `More ${label.toLowerCase()} like ${name}`,
        "Top-rated on Open Library",
        tidy(capPerAuthor(works.map((w) => fromWork(w, `${label}, like ${name}`)))),
      );
    }
  }
  if (author)
    pushRow(
      rows,
      "more",
      `More by ${author}`,
      "Their best-rated books on Open Library",
      tidy(authorWorks.map((w) => fromWork(w, `Also by ${author}`))),
    );
  const kept = await withoutCollections(supabase, rows);
  await addOutsideRatings(kept);
  return kept;
}

/**
 * The last word on every row: no omnibus or box-set editions of prose books, wherever a
 * row's books came from (a friend's shelf, a stored pick, the catalog). Comics keep theirs:
 * collected editions are how most people read them. Rows left with nothing go.
 */
async function withoutCollections(supabase: SupabaseClient, rows: SuggestionRow[]): Promise<SuggestionRow[]> {
  const items = rows.flatMap((r) => r.items);
  const suspects = items.filter((s) => isOddEdition(s.candidate.title, s.candidate.subtitle, s.genres));
  if (suspects.length === 0) return rows;
  // Catalog books say outright whether they're comics.
  const ids = [...new Set(suspects.map((s) => s.bookId).filter((id): id is string => !!id))];
  const comics = new Set<string>();
  if (ids.length > 0) {
    const { data } = await supabase.from("books").select("id").in("id", ids).not("comic_kind", "is", null);
    for (const b of data ?? []) comics.add(b.id as string);
  }
  const odd = new Set(suspects.filter((s) => !(s.bookId && comics.has(s.bookId))).map((s) => s.key));
  return rows.map((r) => ({ ...r, items: r.items.filter((s) => !odd.has(s.key)) })).filter((r) => r.items.length > 0);
}

function pushRow(
  rows: SuggestionRow[],
  id: SuggestionRow["id"],
  title: string,
  note: string | null,
  items: Suggestion[],
) {
  if (items.length > 0) rows.push({ id, title, note, items: items.slice(0, ROW_SIZE) });
}

export async function addOutsideRatings(rows: SuggestionRow[]) {
  const need = rows.flatMap((r) => r.items).filter((s) => !s.rating && s.candidate.openLibraryId);
  if (need.length === 0) return;
  const works = await fillFacts(
    need.map((s) => ({ candidate: s.candidate, rating: null, wantToRead: null, genres: s.genres })),
  );
  works.forEach((w, i) => {
    if (w.rating) need[i].rating = w.rating;
    if (!need[i].genres.length) need[i].genres = w.genres;
  });
}

// ---------------------------------------------------------------------------
// One book: "What readers say"
// ---------------------------------------------------------------------------

export interface ReaderStats {
  ratingsCount: number;
  average: number | null;
  readers: number;
  moods: string[];
  pace: string | null;
}

export interface BookRatings {
  bookWorms: ReaderStats | null;
  openLibrary: (OutsideRating & { wantToRead: number | null; url: string }) | null;
  google: GoogleRating | null;
}

interface RatingBook {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
  open_library_id: string | null;
}

export async function loadBookRatings(supabase: SupabaseClient, book: RatingBook): Promise<BookRatings> {
  const [bookWorms, openLibrary, google] = await Promise.all([
    quietly(
      supabase.rpc("book_reader_stats", { p_book: book.id }).then(({ data, error }) => {
        if (error) throw error;
        const r = (
          data as
            | {
                ratings_count: number;
                average_rating: number | string | null;
                readers: number;
                moods: string[];
                pace: string | null;
              }[]
            | null
        )?.[0];
        if (!r || r.readers === 0) return null;
        return {
          ratingsCount: r.ratings_count,
          average: r.average_rating === null ? null : Number(r.average_rating),
          readers: r.readers,
          moods: r.moods ?? [],
          pace: r.pace,
        } satisfies ReaderStats;
      }),
      null,
      "book_reader_stats",
    ),
    quietly(openLibraryFor(book), null, "Open Library rating"),
    quietly(googleFor(book), null, "Google Books rating"),
  ]);
  return { bookWorms, openLibrary, google };
}

async function openLibraryFor(book: RatingBook): Promise<BookRatings["openLibrary"]> {
  const q =
    book.open_library_id && /^OL\d+W$/.test(book.open_library_id)
      ? `key:/works/${book.open_library_id}`
      : book.isbn13
        ? `isbn:${book.isbn13}`
        : null;
  if (!q) return null;
  const json = await getJson(searchUrl(q, { limit: 1 }));
  const doc = (json as { docs?: Record<string, unknown>[] }).docs?.[0];
  if (!doc) return null;
  const rating = openLibraryRating(doc);
  const key = typeof doc.key === "string" ? doc.key : null;
  const wantToRead = typeof doc.want_to_read_count === "number" ? doc.want_to_read_count : null;
  if (!rating && !wantToRead) return null;
  return {
    average: rating?.average ?? 0,
    count: rating?.count ?? 0,
    source: "Open Library",
    wantToRead,
    url: key ? `https://openlibrary.org${key}` : "https://openlibrary.org",
  };
}

async function googleFor(book: RatingBook): Promise<GoogleRating | null> {
  const q = book.isbn13
    ? `isbn:${book.isbn13}`
    : `intitle:${book.title}${book.authors[0] ? ` inauthor:${book.authors[0]}` : ""}`;
  const params = new URLSearchParams({
    q,
    maxResults: "3",
    printType: "books",
    fields: "items(volumeInfo(averageRating,ratingsCount,infoLink))",
  });
  const key = process.env.GOOGLE_BOOKS_API_KEY;
  if (key) params.set("key", key);
  return parseGoogleRating(await getJson(`https://www.googleapis.com/books/v1/volumes?${params}`));
}

export interface OpenRound {
  roundId: string;
  clubId: string;
  clubName: string;
  title: string;
}

/** The reader's clubs that are taking nominations now, for "Suggest to a club". */
export async function loadOpenRounds(supabase: SupabaseClient): Promise<OpenRound[]> {
  const { data } = await supabase
    .from("book_rounds")
    .select(OPEN_ROUND_COLUMNS)
    .eq("status", "nominating")
    .order("created_at", { ascending: false })
    .limit(20);
  return ((data ?? []) as unknown as { id: string; club_id: string; title: string; club: { name: string } }[]).map(
    (r) => ({ roundId: r.id, clubId: r.club_id, clubName: r.club.name, title: r.title }),
  );
}

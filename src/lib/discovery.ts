import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { awardsForReader, newestOf, type AwardBook } from "@/domain/awards";
import type { BookCandidate } from "@/domain/book-search";
import {
  socialNames,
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
  type SeriesHint,
  type ShelfStatus,
  type Suggestion,
  type SuggestionRow,
} from "@/domain/discovery";
import { isoLanguage } from "@/domain/covers";
import { genre, genresFromSubjects, slugsForGenres } from "@/domain/genres";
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
import {
  lovedSeriesReason,
  lovesSeries,
  nextPosition,
  seriesReached,
  stepFor,
  stepKey,
  swapSkips,
  type SeriesStep,
} from "@/domain/series-next";
import { seriesOfTitles } from "@/lib/book-series";
import { awardList } from "@/lib/award-lists";
import { saveToCatalog } from "@/lib/catalog-writes";
import { readerLanguage } from "@/lib/covers";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";
import { loadPicks, schedulePicks, weeklyPicksOn } from "@/lib/picks";
import { OPEN_ROUND_COLUMNS } from "@/lib/reads";
import { wearLibraryCovers } from "@/lib/suggested-covers";

const TIMEOUT_MS = 5000;
const DAY = 86_400;
const MONTH = 30 * DAY;
/** Enough for "See all" to be worth opening; a row shows 8 before it. */
const ROW_SIZE = 20;
/** Works asked about in one search: the address would get too long past this. */
const WORKS_AT_ONCE = 60;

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

/** `lang` is the reader's language: the edition each work comes with is in it when there is one. */
function searchUrl(q: string, opts: { sort?: string; limit?: number; fields?: string; lang?: string } = {}) {
  const params = new URLSearchParams({
    q,
    fields: opts.fields ?? OPEN_LIBRARY_DISCOVER_FIELDS,
    limit: String(opts.limit ?? 30),
    lang: isoLanguage(opts.lang ?? "eng"),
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
  /** The reader's own series for their copy: null follows the catalog, '' means none. */
  own_series_name: string | null;
  own_series_position: number | string | null;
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
async function trending(lang: string): Promise<OpenLibraryWork[]> {
  const works = parseOpenLibraryWorks(await getJson("https://openlibrary.org/trending/weekly.json?limit=60", 6 * 3600), lang);
  if (works.length === 0) return works;
  // Trending entries carry no ratings, subjects or editions, so ask the search about them.
  const { full, asked } = await worksById(works.flatMap((w) => w.candidate.openLibraryId ?? []), lang);
  // One the search knows but the parse left out is in another language, or an odd copy.
  return works.flatMap((w) => full.get(w.candidate.openLibraryId ?? "") ?? (asked.has(w.candidate.openLibraryId ?? "") ? [] : [w]));
}

/**
 * Works by their id, in one search call: `full` in the reader's language, and every id the search
 * knew (`asked`). Empty when Open Library doesn't answer.
 */
async function worksById(ids: string[], lang: string, revalidate = DAY): Promise<{ full: Map<string, OpenLibraryWork>; asked: Set<string> }> {
  if (ids.length === 0) return { full: new Map(), asked: new Set() };
  const q = `key:(${ids.map((id) => `/works/${id}`).join(" OR ")})`;
  const json = await quietly(getJson(searchUrl(q, { limit: ids.length, lang }), revalidate), null, "works lookup");
  const docs = (json as { docs?: { key?: unknown }[] } | null)?.docs ?? [];
  return {
    full: new Map(parseOpenLibraryWorks(json, lang).map((w) => [w.candidate.openLibraryId ?? "", w])),
    asked: new Set(docs.map((d) => String(d.key ?? "").replace(/^\/works\//, ""))),
  };
}

/**
 * Books from an award's list as suggestions, in the list's order. The list has the title and
 * the author, so a book Open Library can't describe right now is still here, only plainer.
 */
async function fromAwards(books: AwardBook[], lang: string): Promise<Suggestion[]> {
  const ids = [...new Set(books.flatMap((b) => b.entry.workId ?? []))];
  const pages = Array.from({ length: Math.ceil(ids.length / WORKS_AT_ONCE) }, (_, i) => ids.slice(i * WORKS_AT_ONCE, (i + 1) * WORKS_AT_ONCE));
  // Lists of past years never change, and the covers have their own upkeep.
  const found = new Map((await Promise.all(pages.map((page) => worksById(page, lang, MONTH)))).flatMap((r) => [...r.full]));
  return books.map(({ entry: { title, authors, won, workId }, reason }) => {
    const work = workId ? found.get(workId) : undefined;
    const plain = { title, subtitle: null, authors, coverUrl: null, publishedYear: null, pageCount: null, isbn13: null, openLibraryId: workId, googleBooksId: null };
    // The award's own words in English (Open Library often adds a translator to the authors); a
    // reader of another language gets their edition's.
    const candidate = work ? { ...work.candidate, ...(lang === "eng" ? { title, authors } : {}) } : plain;
    return { ...fromWork({ candidate, rating: work?.rating ?? null, wantToRead: null, genres: work?.genres ?? [] }, reason), runnerUp: !won };
  });
}

/**
 * An award's books for this reader. All of them, always: a list with books missing would say
 * the wrong thing about who won and who was up for it. The ones they have are their own copy,
 * with where they've got to.
 */
export async function awardItems(books: AwardBook[], ctx: ReaderContext): Promise<Suggestion[]> {
  const mine = new Map<string, ShelfRow>();
  for (const e of ctx.shelf) for (const k of keysFor(e.book.open_library_id, e.book.title, e.book.authors)) mine.set(k, e);
  return (await fromAwards(books, ctx.lang)).map((s) => {
    const own = keysFor(s.candidate.openLibraryId, s.candidate.title, s.candidate.authors)
      .map((k) => mine.get(k))
      .find(Boolean);
    if (!own) return ctx.annotate({ ...s, whole: true });
    const shelf = own.status as ShelfStatus;
    const coverUrl = own.book.cover_url ?? s.candidate.coverUrl;
    return ctx.annotate({ ...s, whole: true, bookId: own.book.id, shelf, onShelf: shelf === "want_to_read", candidate: { ...s.candidate, coverUrl } });
  });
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
async function bestInGenre(slug: string, lang: string): Promise<OpenLibraryWork[]> {
  const g = genre(slug);
  if (!g) return [];
  const works = parseOpenLibraryWorks(
    await getJson(searchUrl(`subject:"${g.subject}"`, { sort: "rating", limit: 50, lang })),
    lang,
  );
  return works
    .map((w) => ({ ...w, genres: w.genres.includes(slug) ? w.genres : [slug, ...w.genres] }))
    .sort((a, b) => bayesianScore(b.rating, b.wantToRead) - bayesianScore(a.rating, a.wantToRead));
}

/** An author's best-rated books. */
async function byAuthor(author: string, lang: string): Promise<OpenLibraryWork[]> {
  const works = parseOpenLibraryWorks(
    await getJson(searchUrl(`author:"${author.replace(/"/g, "")}"`, { sort: "rating", limit: 30, lang })),
    lang,
  );
  return authorsOwnWorks(
    works.sort((a, b) => bayesianScore(b.rating, b.wantToRead) - bayesianScore(a.rating, a.wantToRead)),
    author,
  );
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

/** "Liu Cixin", "Cixin Liu" and "Liu, Cixin" are one person. */
const personKey = (name: string) => (name.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []).sort().join(" ");
const byThem = (authors: string[], author: string | null) =>
  !author || authors.some((a) => personKey(a) === personKey(author));

/** Finds the book at one place in a series. `outside` also asks other catalogs when ours doesn't have it. */
type SeriesFinder = (
  step: Pick<SeriesStep, "name" | "position">,
  author: string | null,
  outside: boolean,
) => Promise<Suggestion | null>;

/** Looks each place up once, however many rows ask for it. */
function seriesFinder(supabase: SupabaseClient, thorough: boolean, lang: string): SeriesFinder {
  const inCatalog = new Map<string, Promise<Suggestion | null>>();
  const elsewhere = new Map<string, Promise<Suggestion | null>>();
  const once = (kept: typeof inCatalog, key: string, look: () => Promise<Suggestion | null>) => {
    if (!kept.has(key)) kept.set(key, quietly(look(), null, `series ${key}`));
    return kept.get(key)!;
  };
  return async (step, author, outside) => {
    if (!step.name) return null;
    const key = `${stepKey(step)}|${author ? personKey(author) : ""}`;
    const ours = await once(inCatalog, key, () => seriesBookInCatalog(supabase, step.name, step.position, author));
    if (ours || !outside) return ours;
    return once(elsewhere, key, () => seriesBookElsewhere(step.name, step.position, author, thorough, lang));
  };
}

/** The book at this place in a series that Book Worms already has, never a box set of the first few. */
async function seriesBookInCatalog(
  supabase: SupabaseClient,
  name: string,
  position: number,
  author: string | null,
): Promise<Suggestion | null> {
  // Catalogs write one series several ways ("Red Rising", "Red Rising Saga", either apostrophe),
  // so ask loosely and let seriesKey decide.
  const core = name
    .replace(/^(the|a|an)\s+/i, "")
    .replace(/\s+(series|saga|trilogy|cycle|chronicles?|sequence|duology|quartet)$/i, "")
    .replace(/[%_\\]/g, "")
    .replace(/['’‘ʼ]/g, "_");
  const { data, error } = await supabase
    .from("books")
    .select(`${CATALOG_COLUMNS}, comic_kind`)
    .ilike("series_name", `%${core}%`)
    // Split editions sit between numbers ("Oathbringer", 3.1).
    .gte("series_position", position)
    .lt("series_position", position + 1)
    .order("series_position", { ascending: true })
    .limit(30);
  if (error) throw error;
  const row = ((data ?? []) as unknown as (CatalogBook & { comic_kind: string | null })[])
    .filter(
      (b) =>
        seriesKey(b.series_name ?? "") === seriesKey(name) &&
        byThem(b.authors, author) &&
        !isOddEdition(b.title, null, b.subjects ?? [], b.comic_kind !== null),
    )
    .sort((a, b) => Number(a.series_position) - Number(b.series_position) || Number(!a.cover_url) - Number(!b.cover_url))[0];
  if (!row) return null;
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

/**
 * The same from Open Library, when the title gives the number ("… (Series, #2)") or, for a first
 * book, when the series carries its name ("The Hunger Games"). `thorough` then goes through the
 * author's books, asking Hardcover where each one sits.
 */
async function seriesBookElsewhere(
  name: string,
  position: number,
  author: string | null,
  thorough: boolean,
  lang: string,
): Promise<Suggestion | null> {
  const key = seriesKey(name);
  const reason = `Book ${position} of ${name}`;
  const fits = (w: OpenLibraryWork) => {
    if (!byThem(w.candidate.authors, author)) return false;
    const h = seriesHint(w.candidate.title, w.candidate.subtitle);
    if (h) return h.position === position && (!h.name || seriesKey(h.name) === key);
    return position === 1 && !!author && seriesKey(w.candidate.title) === key;
  };
  const works = await quietly(
    getJson(
      searchUrl(`"${name.replace(/"/g, "")}"${author ? ` author:"${author.replace(/"/g, "")}"` : ""}`, { limit: 20, lang }),
    ).then((json) => parseOpenLibraryWorks(json, lang)),
    [] as OpenLibraryWork[],
    "series search",
  );
  const hit = works.find(fits);
  if (hit) return fromWork(hit, reason);
  if (!thorough || !author) return null;
  const theirs = await quietly(byAuthor(author, lang), [] as OpenLibraryWork[], "author");
  const places = await seriesOfTitles(author, theirs.map((w) => w.candidate.title));
  const placed = theirs.find((w) => {
    const p = places[w.candidate.title];
    return p && p.position === position && seriesKey(p.name) === key;
  });
  return placed ? fromWork(placed, reason) : null;
}

/**
 * Where these books sit in their series: the catalog's answer, by book or Open Library work,
 * else what the title says ("Mistborn #3"). Most titles say nothing ("This Inevitable Ruin" is
 * book 7), which is how later books used to slip through.
 */
async function seriesPlaces(
  supabase: SupabaseClient,
  items: Suggestion[],
): Promise<(s: Suggestion) => SeriesHint | null> {
  const ids = [...new Set(items.flatMap((s) => (s.bookId ? [s.bookId] : [])))];
  const works = [
    ...new Set(items.flatMap((s) => (!s.bookId && WORK_ID.test(s.candidate.openLibraryId ?? "") ? [s.candidate.openLibraryId!] : []))),
  ];
  const places = new Map<string, SeriesHint>();
  const ask = async (column: "id" | "open_library_id", values: string[]) => {
    if (values.length === 0) return;
    const { data, error } = await supabase
      .from("books")
      .select("id, open_library_id, series_name, series_position")
      .in(column, values)
      .not("series_name", "is", null)
      .not("series_position", "is", null);
    if (error) throw error;
    for (const b of data ?? [])
      places.set(b[column] as string, { name: b.series_name as string, position: Number(b.series_position) });
  };
  await quietly(Promise.all([ask("id", ids), ask("open_library_id", works)]).then(() => true), false, "series places");
  return (s) =>
    places.get(s.bookId ?? s.candidate.openLibraryId ?? "") ?? seriesHint(s.candidate.title, s.candidate.subtitle);
}

export interface DiscoverOptions {
  /** Home's card only needs a few picks, so it skips the slower rows. */
  quick?: boolean;
  filters?: DiscoverFilters;
}

const today = () => new Date().toISOString().slice(0, 10);

/** What every row needs to know about the reader: their shelf, dismissals, taste, series and people. */
export async function readerContext(supabase: SupabaseClient, userId: string) {
  const [lang, signals, shelf, dismissals, tuned, favorites] = await Promise.all([
    readerLanguage(),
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
      .select(`id, rating, status, moods, reviewed_at, updated_at, own_series_name, own_series_position, book:shown_book!inner(${CATALOG_COLUMNS})`)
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
  const { progress: seriesProgress, info: seriesInfo } = seriesReached(
    shelf.map((e) => ({ ...e, series_name: e.own_series_name, series_position: e.own_series_position })),
  );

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
    /** Their language, as Open Library writes it ("eng"). */
    lang,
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

/** How many series a row may look up outside our catalog (a few cached calls each). */
const SERIES_LOOKUPS = 6;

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
  ctx: Pick<ReaderContext, "seriesProgress" | "lang">,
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
  const json = await getJson(searchUrl(similarQuery(searchSubjects(profile), profile.fiction), { limit: 100, lang: ctx.lang }));
  const exclude = new Set(
    seeds.map((s) => s.book.open_library_id).filter((id): id is string => !!id && WORK_ID.test(id)),
  );
  const matches = similarBooks(profile, parseSimilarWorks(json, ctx.lang), { exclude, disliked })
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
  ctx: Pick<ReaderContext, "seriesProgress" | "lang">,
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
  const { lang, shelf, known, muted, seen, taste, learned, seriesProgress, seriesInfo, signalByKey, annotate } = ctx;
  const seed = `${userId}|${today()}`;
  const maxPages = minLength(taste.maxPages, learned.maxPages);
  // Genres the reader keeps turning down stay out of rows from outside sources;
  // friends' and clubs' picks still show, since a person chose them.
  const outsideAvoid = [...taste.avoidGenres, ...learned.avoid];

  const tidy = (items: Suggestion[], mix = false, outside = true): Suggestion[] => {
    const allowed = items.filter(
      (s) =>
        withinTaste(s, outside ? outsideAvoid : taste.avoidGenres, maxPages) &&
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

  const findInSeries = seriesFinder(supabase, !opts.quick, lang);
  /**
   * Books that skip ahead become the one this reader would read next (src/domain/series-next.ts).
   * Rows from people look further for it, except on Home, which shouldn't wait; the rest make do
   * with our own catalog. Every row's books go through here before tidy, but the series row's.
   */
  const inOrder = async (
    items: Suggestion[],
    from: "people" | "outside",
    reasonFor?: Parameters<typeof swapSkips>[4],
  ): Promise<Suggestion[]> => {
    const seriesFor = await seriesPlaces(supabase, items);
    const steps = new Map<string, { step: SeriesStep; author: string | null }>();
    for (const s of items) {
      const step = stepFor(seriesFor(s), seriesProgress);
      if (step && !steps.has(stepKey(step))) steps.set(stepKey(step), { step, author: s.candidate.authors[0] ?? null });
    }
    const found = new Map(
      await Promise.all(
        [...steps].map(
          async ([key, { step, author }], i) =>
            [key, await findInSeries(step, author, from === "people" && !opts.quick && i < SERIES_LOOKUPS)] as const,
        ),
      ),
    );
    return swapSkips(items, seriesFor, seriesProgress, found, reasonFor);
  };

  // Looked up together with the first row, since each may ask another catalog. Neither can fail.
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
  const friendsInOrder = inOrder(friendItems, "people", (step, _, people) => lovedSeriesReason(people, step));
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
  const clubsInOrder = inOrder(clubItems, "people");

  // 1. Continue your series, the ones they were in most recently first.
  if (!opts.quick || seriesInfo.size > 0) {
    const nexts = await Promise.all(
      [...seriesInfo]
        .map(([key, s]) => ({ ...s, reached: seriesProgress.get(key) ?? 0 }))
        .filter((s) => !s.reading && (s.count === null || s.reached < s.count))
        .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
        .slice(0, 2 * SERIES_LOOKUPS)
        .map((s, i) => findInSeries({ name: s.name, position: nextPosition(s.reached) }, s.author, i < SERIES_LOOKUPS)),
    );
    pushRow(
      rows,
      "series",
      "Continue your series",
      "The next book in series you've read",
      tidy(nexts.filter((n): n is Suggestion => !!n)),
    );
  }

  // Asked for early: it waits on nothing above, and has its place further down.
  // A length filter would leave some of an award's books out, so then there is no row.
  const awardGenres = (taste.genres.length ? taste.genres : genresRead(shelf)).filter((g) => !outsideAvoid.includes(g));
  const honored =
    opts.quick || opts.filters?.length
      ? Promise.resolve([])
      : quietly(awardItems(newestOf(awardsForReader(awardGenres, opts.filters?.genre ?? null, (a, c) => awardList(a, c).length > 0), awardList), ctx), [], "awards");

  // Picked for you: the reader's weekly Claude picks, made in the background (see src/lib/picks.ts).
  // Readers can switch them off (Settings → Privacy); then there is no row and nothing is made.
  const [picked, picksOn] = await Promise.all([
    quietly(loadPicks(supabase, userId), null, "picks"),
    quietly(weeklyPicksOn(supabase, userId), true, "picks setting"),
  ]);
  if (picked && picksOn) pushRow(rows, "picked", picked.title, picked.note, tidy(await inOrder(picked.items, "outside")));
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
  const fromFriends = await friendsInOrder;
  // Their next book may already be under "Continue your series": say there who loves the series.
  const continued = new Map(rows.find((r) => r.id === "series")?.items.map((s) => [s.key, s]));
  for (const s of fromFriends) {
    const card = continued.get(s.key);
    if (card && !card.social) card.social = lovesSeries(s.people);
  }
  pushRow(
    rows,
    "friends",
    "From your people",
    "Rated 4★ or more by friends and clubmates",
    tidy(fromFriends, false, false),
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
        tidy(await inOrder(blend.items, "outside")),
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
      const works = await quietly(bestInGenre(g, ctx.lang), [], `genre ${g}`);
      return works.map((w) => fromWork(w, `Well-loved ${label.toLowerCase()}`));
    }),
  );
  const genreOrdered = await Promise.all(genreRows.map((items) => inOrder(items, "outside")));
  genreSlugs.forEach((g, i) => {
    const label = genre(g)?.label ?? g;
    pushRow(rows, "genre", `More ${label.toLowerCase()} for you`, null, tidy(genreOrdered[i], true));
  });

  // The newest year of the awards for the reader's genres. Not tidied, mixed or cut like the
  // other rows: whoever won, won, also when the reader has the book or turned it down.
  const awards = await honored;
  if (awards.length > 0) rows.push({ id: "awards", title: "Award winners", note: "The latest winners and nominees", items: awards });

  // 6. Your clubs want these.
  const clubOrdered = await clubsInOrder;
  pushRow(rows, "clubs", "Your clubs want these", "On 2 or more members' wishlists", tidy(clubOrdered, false, false));

  // 7. Trending.
  const trend = await quietly(trending(lang), [], "trending");
  pushRow(
    rows,
    "trending",
    "Popular this week",
    "What readers are adding to their lists",
    tidy(
      await inOrder(
        trend.map((w) => fromWork(w, "Trending on Open Library")),
        "outside",
      ),
      true,
    ),
  );

  // General rows first; rows were built in the order their data arrives.
  rows.sort((a, b) => ROW_ORDER.indexOf(a.id) - ROW_ORDER.indexOf(b.id));
  const kept = await withoutCollections(supabase, rows);
  await Promise.all([addOutsideRatings(kept), wearRowCovers(supabase, kept, ctx.lang)]);
  return kept;
}

const ROW_ORDER: SuggestionRow["id"][] = [
  "picked",
  "series",
  "friends",
  "loved",
  "awards",
  "genre",
  "together",
  "clubs",
  "trending",
];

/** The genres somebody reads most, for a reader who never said which they like. */
function genresRead(shelf: ShelfRow[]): string[] {
  const counts = new Map<string, number>();
  for (const e of shelf) if (e.status === "finished" || e.status === "reading") for (const g of (e.book.subjects ?? []).slice(0, 2)) counts.set(g, (counts.get(g) ?? 0) + 1);
  return [...counts].sort((a, b) => b[1] - a[1]).map(([g]) => g);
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
    author ? quietly(byAuthor(author, ctx.lang), [], "author") : Promise.resolve([] as OpenLibraryWork[]),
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
      const works = await quietly(bestInGenre(g, ctx.lang), [], `genre ${g}`);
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
  await Promise.all([addOutsideRatings(kept), wearRowCovers(supabase, kept, ctx.lang)]);
  return kept;
}

/**
 * The last word on every row: no omnibus or box-set editions of prose books, wherever a
 * row's books came from (a friend's shelf, a stored pick, the catalog). Comics keep theirs:
 * collected editions are how most people read them. Rows left with nothing go.
 */
async function withoutCollections(supabase: SupabaseClient, rows: SuggestionRow[]): Promise<SuggestionRow[]> {
  const items = rows.flatMap((r) => r.items);
  // An award's list stays whole, a box set that won included.
  const suspects = items.filter((s) => !s.whole && isOddEdition(s.candidate.title, s.candidate.subtitle, s.genres));
  if (suspects.length === 0) return rows;
  // Catalog books say outright whether they're comics.
  const ids = [...new Set(suspects.map((s) => s.bookId).filter((id): id is string => !!id))];
  const comics = new Set<string>();
  if (ids.length > 0) {
    const { data } = await supabase.from("books").select("id").in("id", ids).not("comic_kind", "is", null);
    for (const b of data ?? []) comics.add(b.id as string);
  }
  const odd = new Set(suspects.filter((s) => !(s.bookId && comics.has(s.bookId))).map((s) => s.key));
  return rows.map((r) => ({ ...r, items: r.items.filter((s) => s.whole || !odd.has(s.key)) })).filter((r) => r.items.length > 0);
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

/**
 * Every row's books in the covers they'd have in the reader's library. The start of each row
 * is on screen first, so those are looked up first. "Read it together" is their own copies.
 */
export function wearRowCovers(supabase: SupabaseClient, rows: SuggestionRow[], lang: string): Promise<void> {
  const inOrder = rows.flatMap((r) => r.items.map((s, place) => ({ s, place }))).sort((a, b) => a.place - b.place);
  return wearLibraryCovers(supabase, inOrder.filter(({ s }) => !s.onShelf && !s.shelf).map(({ s }) => s.candidate), lang);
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

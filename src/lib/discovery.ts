import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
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
  parseOpenLibraryWorks,
  seriesHint,
  seriesKey,
  skipsAhead,
  socialLine,
  withinTaste,
  type DiscoverFilters,
  type GoogleRating,
  type OpenLibraryWork,
  type OutsideRating,
  type Suggestion,
  type SuggestionRow,
} from "@/domain/discovery";
import { genre, genresFromSubjects } from "@/domain/genres";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";

const TIMEOUT_MS = 5000;
const DAY = 86_400;
const ROW_SIZE = 12;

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
async function quietly<T>(work: PromiseLike<T>, fallback: T, what: string): Promise<T> {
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

interface ShelfRow {
  id: string;
  status: string;
  rating: number | null;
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
  return works.sort((a, b) => bayesianScore(b.rating, b.wantToRead) - bayesianScore(a.rating, a.wantToRead));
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
  if (book.id) await supabase.rpc("set_book_subjects", { p_book: book.id, p_subjects: subjects });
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
async function readerContext(supabase: SupabaseClient, userId: string) {
  const [signals, shelf, dismissals, taste] = await Promise.all([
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
      .select(`id, rating, status, reviewed_at, updated_at, book:books!inner(${CATALOG_COLUMNS})`)
      .eq("user_id", userId)
      .then(({ data }) => (data ?? []) as unknown as ShelfRow[]),
    supabase
      .from("discovery_dismissals")
      .select("item_key, authors, until")
      .eq("user_id", userId)
      .then(({ data }) => (data ?? []) as { item_key: string; authors: string[]; until: string | null }[]),
    loadTaste(supabase, userId),
  ]);

  const now = new Date().toISOString();
  const known = new Set<string>(dismissals.filter((d) => !d.until || d.until > now).map((d) => d.item_key));
  for (const e of shelf) keysFor(e.book.open_library_id, e.book.title, e.book.authors).forEach((k) => known.add(k));
  // "Not now" is about one book, so only "Not interested" counts toward muting an author.
  const muted = mutedAuthors(dismissals.filter((d) => !d.until));
  const seen = new Set<string>();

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

  return { shelf, known, muted, seen, taste, seriesProgress, seriesInfo, signalByKey, annotate };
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
 * The reader's suggestion rows, in order: series to continue, books to read with a friend,
 * their people's favourites, "Because you loved …", their genres, their clubs' wishlists,
 * then what's trending. Rows with nothing to show are left out.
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
  const { shelf, known, muted, seen, taste, seriesProgress, seriesInfo, signalByKey, annotate } = ctx;
  const seed = `${userId}|${today()}`;

  const tidy = (items: Suggestion[], mix = false): Suggestion[] => {
    const allowed = items.filter(
      (s) =>
        withinTaste(s, taste.avoidGenres, taste.maxPages) &&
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
  pushRow(rows, "friends", "From your people", "Rated 4★ or more by friends and clubmates", tidy(friendItems));

  // 4. Because you loved … : the reader's favourites (shelf and taste setup), a different one first each day.
  const favourites: {
    id?: string;
    title: string;
    authors: string[];
    open_library_id: string | null;
    subjects?: string[];
    subjects_checked_at?: string | null;
  }[] = [
    ...shelf
      .filter((e) => (e.rating ?? 0) >= 8)
      .sort(
        (a, b) =>
          (b.rating ?? 0) - (a.rating ?? 0) ||
          (b.reviewed_at ?? b.updated_at).localeCompare(a.reviewed_at ?? a.updated_at),
      )
      .slice(0, 6)
      .map((e) => e.book),
    ...taste.loved.map((c) => ({ title: c.title, authors: c.authors, open_library_id: c.openLibraryId })),
  ];
  const seeds: { title: string; genre: string }[] = [];
  for (const f of dailyMix(favourites, seed, 4)) {
    const genres = await quietly(genresFor(supabase, f), f.subjects ?? [], "subjects");
    const g = genres.find((slug) => !seeds.some((s) => s.genre === slug) && !taste.avoidGenres.includes(slug));
    if (g) seeds.push({ title: f.title, genre: g });
    if (seeds.length >= (opts.quick ? 1 : 2)) break;
  }
  const lovedRows = await Promise.all(seeds.map((s) => quietly(bestInGenre(s.genre), [], `genre ${s.genre}`)));
  seeds.forEach((s, i) => {
    const label = genre(s.genre)?.label ?? s.genre;
    pushRow(
      rows,
      "loved",
      `Because you loved ${s.title}`,
      `Top-rated ${label.toLowerCase()} on Open Library`,
      tidy(
        lovedRows[i].map((w) => fromWork(w, `${label}, like ${s.title}`)),
        true,
      ),
    );
  });

  // 5. Your genres: from the taste setup or the genre filter, when "Because you loved" doesn't cover them.
  const wanted = [...new Set([...(opts.filters?.genre ? [opts.filters.genre] : []), ...taste.genres])].filter(
    (g) => !seeds.some((s) => s.genre === g),
  );
  const genreSlugs = wanted.slice(0, opts.quick ? 1 : opts.filters?.genre ? 1 : 2);
  const genreRows = await Promise.all(genreSlugs.map((g) => quietly(bestInGenre(g), [], `genre ${g}`)));
  genreSlugs.forEach((g, i) => {
    const label = genre(g)?.label ?? g;
    pushRow(
      rows,
      "genre",
      `Top ${label.toLowerCase()} for you`,
      "Well-rated on Open Library",
      tidy(
        genreRows[i].map((w) => fromWork(w, `Top-rated ${label.toLowerCase()}`)),
        true,
      ),
    );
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
  pushRow(rows, "clubs", "Your clubs want these", "On 2 or more members' wishlists", tidy(clubItems));

  // 7. Trending.
  const trend = await quietly(trending(), [], "trending");
  pushRow(
    rows,
    "trending",
    "Trending this week",
    "What Open Library readers are adding",
    tidy(
      trend.map((w) => fromWork(w, "Trending on Open Library")),
      true,
    ),
  );

  await addOutsideRatings(rows);
  return rows;
}

function socialNames(list: { display_name: string }[]) {
  const n = list.map((p) => p.display_name.split(/\s+/)[0]);
  return n.length <= 2 ? n.join(" and ") : `${n[0]}, ${n[1]} and ${n.length - 2} more`;
}

/** "More like this": the same author, then the same genre. */
export async function loadMoreLike(
  supabase: SupabaseClient,
  userId: string,
  ref: { bookId?: string | null; openLibraryId?: string | null; title: string; authors: string[] },
): Promise<SuggestionRow[]> {
  const { known, muted, seen, taste, seriesProgress, annotate } = await readerContext(supabase, userId);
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
  const [genres, authorWorks] = await Promise.all([
    quietly(genresFor(supabase, book), [], "subjects"),
    author ? quietly(byAuthor(author), [], "author") : Promise.resolve([] as OpenLibraryWork[]),
  ]);
  const g = genres.find((x) => !taste.avoidGenres.includes(x));
  const genreWorks = g ? await quietly(bestInGenre(g), [], `genre ${g}`) : [];

  const tidy = (items: Suggestion[]) =>
    filterSuggestions(
      items.filter(
        (s) =>
          withinTaste(s, taste.avoidGenres, taste.maxPages) &&
          !skipsAhead(seriesHint(s.candidate.title, s.candidate.subtitle), seriesProgress),
      ),
      known,
      muted,
      seen,
    ).map(annotate);
  const rows: SuggestionRow[] = [];
  if (author)
    pushRow(
      rows,
      "more",
      `More by ${author}`,
      "Their best-rated books on Open Library",
      tidy(authorWorks.map((w) => fromWork(w, `Also by ${author}`))),
    );
  if (g) {
    const label = genre(g)?.label ?? g;
    pushRow(
      rows,
      "more",
      `More ${label.toLowerCase()} like ${book.title}`,
      "Top-rated on Open Library",
      tidy(capPerAuthor(genreWorks.map((w) => fromWork(w, `${label}, like ${book.title}`)))),
    );
  }
  await addOutsideRatings(rows);
  return rows;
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

async function addOutsideRatings(rows: SuggestionRow[]) {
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
    .select("id, club_id, title, club:clubs!inner(name)")
    .eq("status", "nominating")
    .order("created_at", { ascending: false })
    .limit(20);
  return ((data ?? []) as unknown as { id: string; club_id: string; title: string; club: { name: string } }[]).map(
    (r) => ({ roundId: r.id, clubId: r.club_id, clubName: r.club.name, title: r.title }),
  );
}

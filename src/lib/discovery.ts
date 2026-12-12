import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import type { BookCandidate } from "@/domain/book-search";
import {
  bayesianScore,
  filterSuggestions,
  friendsReason,
  keysFor,
  matchKey,
  mutedAuthors,
  OPEN_LIBRARY_DISCOVER_FIELDS,
  openLibraryRating,
  parseGoogleRating,
  parseOpenLibraryWorks,
  type GoogleRating,
  type OpenLibraryWork,
  type OutsideRating,
  type Suggestion,
  type SuggestionRow,
} from "@/domain/discovery";
import { genre, genresFromSubjects } from "@/domain/genres";

const TIMEOUT_MS = 5000;
const DAY = 86_400;
const ROW_SIZE = 12;

async function getJson(url: string, revalidate = DAY): Promise<unknown> {
  const res = await fetch(url, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Accept: "application/json", "User-Agent": "Aurora/0.1 (book club app)" },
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

interface LovedRow {
  match_key: string;
  book_id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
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

interface SeedBook {
  id: string;
  title: string;
  authors: string[];
  open_library_id: string | null;
  subjects: string[];
  subjects_checked_at: string | null;
}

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
});

/** Open Library's weekly trending list. Refreshed every few hours. */
async function trending(): Promise<OpenLibraryWork[]> {
  const works = parseOpenLibraryWorks(await getJson("https://openlibrary.org/trending/weekly.json?limit=40", 6 * 3600));
  // Trending entries don't carry ratings; fill them in with one search.
  return fillRatings(works);
}

/** Adds Open Library ratings to works that lack them, in one search call. */
async function fillRatings(works: OpenLibraryWork[]): Promise<OpenLibraryWork[]> {
  const missing = works.filter((w) => !w.rating && w.candidate.openLibraryId).slice(0, 40);
  if (missing.length === 0) return works;
  const q = `key:(${missing.map((w) => `/works/${w.candidate.openLibraryId}`).join(" OR ")})`;
  const json = await quietly(
    getJson(searchUrl(q, { limit: missing.length, fields: "key,ratings_average,ratings_count,want_to_read_count" })),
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
    };
  });
}

/** Well-rated books in one genre, best first. */
async function bestInGenre(slug: string): Promise<OpenLibraryWork[]> {
  const g = genre(slug);
  if (!g) return [];
  const works = parseOpenLibraryWorks(
    await getJson(searchUrl(`subject:"${g.subject}"`, { sort: "rating", limit: 40 })),
  );
  return works.sort((a, b) => bayesianScore(b.rating, b.wantToRead) - bayesianScore(a.rating, a.wantToRead));
}

/** Looks up and saves a book's genres from Open Library, once per book. */
async function ensureSubjects(supabase: SupabaseClient, book: SeedBook): Promise<string[]> {
  if (book.subjects.length > 0 || book.subjects_checked_at) return book.subjects;
  let subjects: string[] = [];
  if (book.open_library_id) {
    const json = await getJson(searchUrl(`key:/works/${book.open_library_id}`, { limit: 1, fields: "key,subject" }));
    subjects = genresFromSubjects((json as { docs?: { subject?: unknown }[] }).docs?.[0]?.subject);
  } else {
    const q = `title:"${book.title.replace(/"/g, "")}"${book.authors[0] ? ` author:"${book.authors[0].replace(/"/g, "")}"` : ""}`;
    const json = await getJson(searchUrl(q, { limit: 1, fields: "key,subject" }));
    subjects = genresFromSubjects((json as { docs?: { subject?: unknown }[] }).docs?.[0]?.subject);
  }
  await supabase.rpc("set_book_subjects", { p_book: book.id, p_subjects: subjects });
  return subjects;
}

export interface DiscoverOptions {
  /** Home's card only needs a few picks, so it skips the slower rows. */
  quick?: boolean;
}

/**
 * The reader's suggestion rows, in order: their people, "Because you loved …", their
 * clubs' wishlists, then what's trending. Rows with nothing to show are left out.
 */
export async function loadDiscover(
  supabase: SupabaseClient,
  userId: string,
  opts: DiscoverOptions = {},
): Promise<SuggestionRow[]> {
  const [loved, clubs, shelf, dismissals] = await Promise.all([
    quietly(
      supabase.rpc("friends_loved", { p_limit: 30 }).then(({ data, error }) => {
        if (error) throw error;
        return (data ?? []) as LovedRow[];
      }),
      [] as LovedRow[],
      "friends_loved",
    ),
    opts.quick
      ? Promise.resolve([] as ClubWantRow[])
      : quietly(
          supabase.rpc("club_wants", { p_limit: 20 }).then(({ data, error }) => {
            if (error) throw error;
            return (data ?? []) as ClubWantRow[];
          }),
          [] as ClubWantRow[],
          "club_wants",
        ),
    supabase
      .from("user_books")
      .select(
        "rating, status, reviewed_at, updated_at, book:books!inner(id, title, authors, open_library_id, subjects, subjects_checked_at)",
      )
      .eq("user_id", userId)
      .then(
        ({ data }) =>
          (data ?? []) as unknown as {
            rating: number | null;
            status: string;
            reviewed_at: string | null;
            updated_at: string;
            book: SeedBook;
          }[],
      ),
    supabase
      .from("discovery_dismissals")
      .select("item_key, authors")
      .eq("user_id", userId)
      .then(({ data }) => (data ?? []) as { item_key: string; authors: string[] }[]),
  ]);

  const known = new Set<string>(dismissals.map((d) => d.item_key));
  for (const e of shelf) keysFor(e.book.open_library_id, e.book.title, e.book.authors).forEach((k) => known.add(k));
  const muted = mutedAuthors(dismissals);
  const seen = new Set<string>();
  const rows: SuggestionRow[] = [];

  // 1. From your people.
  const friendItems: Suggestion[] = loved.map((r) => {
    const people = r.lovers.slice(0, 5).map((p) => ({
      username: p.username,
      displayName: p.display_name,
      avatarUrl: p.avatar_url,
      rating: p.rating,
    }));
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
    };
  });
  pushRow(
    rows,
    "friends",
    "From your people",
    "Rated 4★ or more by friends and clubmates",
    filterSuggestions(friendItems, known, muted, seen),
  );

  // 2. Because you loved … (the reader's best-rated recent books with a known genre).
  const favourites = shelf
    .filter((e) => (e.rating ?? 0) >= 8)
    .sort(
      (a, b) =>
        (b.rating ?? 0) - (a.rating ?? 0) ||
        (b.reviewed_at ?? b.updated_at).localeCompare(a.reviewed_at ?? a.updated_at),
    )
    .slice(0, opts.quick ? 2 : 4);
  const seeds: { book: SeedBook; genre: string }[] = [];
  for (const f of favourites) {
    const genres = await quietly(ensureSubjects(supabase, f.book), f.book.subjects, "subjects");
    const g = genres.find((slug) => !seeds.some((s) => s.genre === slug));
    if (g) seeds.push({ book: f.book, genre: g });
    if (seeds.length >= (opts.quick ? 1 : 2)) break;
  }
  const lovedRows = await Promise.all(seeds.map((s) => quietly(bestInGenre(s.genre), [], `genre ${s.genre}`)));
  seeds.forEach((s, i) => {
    const label = genre(s.genre)?.label ?? s.genre;
    const items = lovedRows[i].map((w) => fromWork(w, `${label}, like ${s.book.title}`));
    pushRow(
      rows,
      "loved",
      `Because you loved ${s.book.title}`,
      `Top-rated ${label.toLowerCase()} on Open Library`,
      filterSuggestions(items, known, muted, seen),
    );
  });

  // 3. Your clubs want these.
  const clubItems: Suggestion[] = clubs.map((c) => ({
    key: c.match_key,
    bookId: c.book_id,
    candidate: catalogCandidate(c),
    reason: `${c.wanted_count} people in ${c.club_name} want this`,
    people: [],
    rating: null,
    pages: c.page_count,
    moods: [],
  }));
  pushRow(
    rows,
    "clubs",
    "Your clubs want these",
    "On 2 or more members' wishlists",
    filterSuggestions(clubItems, known, muted, seen),
  );

  // 4. Trending.
  const trend = await quietly(trending(), [], "trending");
  pushRow(
    rows,
    "trending",
    "Trending this week",
    "What Open Library readers are adding",
    filterSuggestions(
      trend.map((w) => fromWork(w, "Trending on Open Library")),
      known,
      muted,
      seen,
    ),
  );

  // Friends' picks have outside ratings too when Open Library knows them.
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
  const works = await fillRatings(need.map((s) => ({ candidate: s.candidate, rating: null, wantToRead: null })));
  works.forEach((w, i) => {
    if (w.rating) need[i].rating = w.rating;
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

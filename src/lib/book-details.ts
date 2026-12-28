import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { after } from "next/server";
import { cache } from "react";
import { cleanDescription, descriptionSourceUrl, sortPeople, type BookPerson, type DescriptionSource } from "@/domain/book-page";
import { COMICS_GENRE, genre, genresFromSubjects } from "@/domain/genres";
import { awardsOf, type BookAward } from "@/lib/award-lists";
import { loadBookRatings, type BookRatings } from "@/lib/discovery";
import { saveToCatalog } from "@/lib/catalog-writes";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";
import { createClient } from "@/lib/supabase/server";
import { lookUpAudioChaptersIfDue } from "@/lib/audio-chapters";
import { linkTradeIfDue } from "@/lib/trade-links";

const TIMEOUT_MS = 5000;

async function getJson(url: string): Promise<unknown> {
  // Open Library lookups share one polite client (request limits, who we are).
  if (new URL(url).host === "openlibrary.org") return openLibraryJson(url, { timeoutMs: TIMEOUT_MS });
  const res = await fetch(url, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
    next: { revalidate: 86_400 },
  });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

export interface BookDetails {
  description: string | null;
  descriptionSource: DescriptionSource | null;
  /** The book's page at that catalog, for the credit link. */
  descriptionUrl: string | null;
  genres: { slug: string; label: string }[];
  publishedYear: number | null;
  pageCount: number | null;
  /** Length of the audiobook edition the chapter times come from, when one is known. */
  audioSeconds: number | null;
  /** What it won, then what it was up for: "Won the Pulitzer Prize for Fiction, 2025". */
  awards: BookAward[];
}

interface DetailsRow {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
  open_library_id: string | null;
  google_books_id: string | null;
  description: string | null;
  published_year: number | null;
  page_count: number | null;
  audio_seconds: number | null;
  description_source?: DescriptionSource | null;
  details_checked_at?: string | null;
  subjects?: string[] | null;
  subjects_checked_at?: string | null;
}

const BASE = "id, title, authors, isbn13, open_library_id, google_books_id, description, published_year, page_count, audio_seconds";

const labels = (slugs: readonly string[] | null | undefined) =>
  (slugs ?? []).flatMap((slug) => {
    const g = genre(slug);
    return g ? [{ slug, label: g.label }] : [];
  });

/** Open Library's work record: the description and the subjects, in one request. */
async function openLibraryWork(book: DetailsRow): Promise<{ description: string | null; subjects: unknown } | null> {
  let workId = book.open_library_id && /^OL\d+W$/.test(book.open_library_id) ? book.open_library_id : null;
  if (!workId && book.isbn13) {
    const found = (await getJson(`https://openlibrary.org/search.json?q=isbn:${book.isbn13}&fields=key&limit=1`)) as { docs?: { key?: unknown }[] };
    const key = found.docs?.[0]?.key;
    workId = typeof key === "string" ? (/OL\d+W$/.exec(key)?.[0] ?? null) : null;
  }
  if (!workId) return null;
  const work = (await getJson(`https://openlibrary.org/works/${workId}.json`)) as { description?: unknown; subjects?: unknown };
  return { description: cleanDescription(work.description), subjects: work.subjects };
}

async function googleDescription(book: DetailsRow): Promise<string | null> {
  const q = book.isbn13 ? `isbn:${book.isbn13}` : `intitle:${book.title}${book.authors[0] ? ` inauthor:${book.authors[0]}` : ""}`;
  const params = new URLSearchParams({ q, maxResults: "3", printType: "books", fields: "items(volumeInfo(title,description))" });
  const key = process.env.GOOGLE_BOOKS_API_KEY;
  if (key) params.set("key", key);
  const json = (await getJson(`https://www.googleapis.com/books/v1/volumes?${params}`)) as {
    items?: { volumeInfo?: { description?: unknown } }[];
  };
  for (const item of json.items ?? []) {
    const text = cleanDescription(item.volumeInfo?.description);
    if (text) return text;
  }
  return null;
}

async function attempt<T>(work: () => Promise<T>, what: string): Promise<T | null> {
  try {
    return await work();
  } catch (error) {
    console.warn(`Book details: ${what} failed`, error);
    return null;
  }
}

/**
 * What the book page says about the book itself: description, genres, year and pages.
 * The first visit looks the description (and genres) up and the server saves them on the catalog row;
 * later visits read the row. Never throws: an unreachable catalog just means no description
 * this time, and the next visit tries again.
 */
export async function loadBookDetails(supabase: SupabaseClient, bookId: string): Promise<BookDetails | null> {
  let { data: book, error } = await supabase
    .from("books")
    .select(`${BASE}, description_source, details_checked_at, subjects, subjects_checked_at`)
    .eq("id", bookId)
    .maybeSingle<DetailsRow>();
  // Before the book-page migration has run there are no "checked" columns: show what's stored.
  const migrated = !error;
  if (error) ({ data: book, error } = await supabase.from("books").select(BASE).eq("id", bookId).maybeSingle<DetailsRow>());
  if (!book) return null;

  let description = book.description;
  let source = book.description_source ?? null;
  let subjects = book.subjects ?? [];

  if (migrated && !description && !book.details_checked_at) {
    const work = await attempt(() => openLibraryWork(book), "Open Library work");
    let reached = work !== null || (!book.open_library_id && !book.isbn13);
    if (work?.description) {
      description = work.description;
      source = "open_library";
    } else {
      const google = await attempt(async () => ({ text: await googleDescription(book) }), "Google Books description");
      reached = reached || google !== null;
      if (google?.text) {
        description = google.text;
        source = "google_books";
      }
    }
    // Only remember "nothing found" when a catalog actually answered.
    if (description || reached) {
      await saveToCatalog("set_book_details", { p_book: book.id, p_description: description, p_source: source });
    }
    if (work && subjects.length === 0 && !book.subjects_checked_at) {
      const found = genresFromSubjects(work.subjects);
      if (found.length > 0) {
        subjects = found;
        await saveToCatalog("set_book_subjects", { p_book: book.id, p_subjects: found });
      }
    }
  }

  // A comic (a trade from the Books tab, say): once the page is sent, link it to the single
  // issues it collects if nobody has yet. The next visit shows "Collects …".
  if (migrated && subjects.includes(COMICS_GENRE)) after(() => linkTradeIfDue(book.id));
  // No audiobook chapter times yet: once the page is sent, look them up on Audible (once per
  // book). The next visit's Chapter tab and chapter count have them.
  else if (migrated) after(() => lookUpAudioChaptersIfDue(book.id));

  return {
    description,
    descriptionSource: description ? source : null,
    descriptionUrl:
      description && source
        ? descriptionSourceUrl(source, {
            title: book.title,
            authors: book.authors,
            isbn13: book.isbn13,
            openLibraryId: book.open_library_id,
            googleBooksId: book.google_books_id,
          })
        : null,
    genres: labels(subjects).slice(0, 3),
    publishedYear: book.published_year,
    pageCount: book.page_count,
    audioSeconds: book.audio_seconds,
    awards: awardsOf(book),
  };
}

/** Friends and clubmates who have this book, in the order the page lists them. */
export async function loadBookPeople(supabase: SupabaseClient, bookId: string): Promise<BookPerson[]> {
  const { data, error } = await supabase.rpc("book_people", { p_book: bookId });
  // Before the migration has run: nobody, rather than an error page.
  if (error) return [];
  return sortPeople(
    ((data ?? []) as (Omit<BookPerson, "progress_percent"> & { progress_percent: number | string })[]).map((p) => ({
      ...p,
      progress_percent: Number(p.progress_percent),
    })),
  );
}

/** One lookup per request, shared by the header (friends' photos) and "With your people". */
export const getBookPeople = cache(async (bookId: string) => loadBookPeople(await createClient(), bookId));

/** One lookup per request, shared by the header (genres) and the About card. */
export const getBookDetails = cache(async (bookId: string) => loadBookDetails(await createClient(), bookId));

/** One lookup per request, shared by the header (the headline rating) and "What readers say". */
export const getBookRatings = cache(async (bookId: string): Promise<BookRatings | null> => {
  const supabase = await createClient();
  const { data: book } = await supabase
    .from("books")
    .select("id, title, authors, isbn13, open_library_id")
    .eq("id", bookId)
    .maybeSingle<{ id: string; title: string; authors: string[]; isbn13: string | null; open_library_id: string | null }>();
  return book ? loadBookRatings(supabase, book) : null;
});

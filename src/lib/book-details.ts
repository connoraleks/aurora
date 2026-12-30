import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { after } from "next/server";
import { cache } from "react";
import { cleanDescription, descriptionSourceUrl, editionDescription, isEnglish, sortPeople, type BookPerson, type DescriptionSource } from "@/domain/book-page";
import { chapterCount, mergeChapters } from "@/domain/chapters";
import { COMICS_GENRE, genre, genresFromSubjects } from "@/domain/genres";
import { sameTitle } from "@/domain/get-a-copy";
import { inTime } from "@/domain/wait";
import { awardsOf, type BookAward } from "@/lib/award-lists";
import { loadBookRatings, type BookRatings } from "@/lib/discovery";
import { saveToCatalog } from "@/lib/catalog-writes";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";
import { createClient } from "@/lib/supabase/server";
import { audioLookupDue, lookUpAudio } from "@/lib/audio-chapters";
import { linkTradeIfDue } from "@/lib/trade-links";

const TIMEOUT_MS = 5000;
/** How long the first visit waits for the audiobook's length (Audible answers in under a second). */
const AUDIO_WAIT_MS = 2000;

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
  /**
   * This visit's own look for the audiobook: "found" saved its length (and chapters) just now,
   * so what was read beside this is out of date; "late" is still going, for the next visit.
   */
  audioLookup: "found" | "late" | null;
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
  audible_asin?: string | null;
  comic_kind?: string | null;
  audio_chapters_source?: string | null;
  audio_chapters_checked_at?: string | null;
}

const BASE = "id, title, authors, isbn13, open_library_id, google_books_id, description, published_year, page_count, audio_seconds";

const labels = (slugs: readonly string[] | null | undefined) =>
  (slugs ?? []).flatMap((slug) => {
    const g = genre(slug);
    return g ? [{ slug, label: g.label }] : [];
  });

/** Open Library's work record: the description, in whatever language it has, and the subjects. */
async function openLibraryWork(book: DetailsRow): Promise<{ id: string; description: string | null; subjects: unknown } | null> {
  let workId = book.open_library_id && /^OL\d+W$/.test(book.open_library_id) ? book.open_library_id : null;
  if (!workId && book.isbn13) {
    const found = (await getJson(`https://openlibrary.org/search.json?q=isbn:${book.isbn13}&fields=key&limit=1`)) as { docs?: { key?: unknown }[] };
    const key = found.docs?.[0]?.key;
    workId = typeof key === "string" ? (/OL\d+W$/.exec(key)?.[0] ?? null) : null;
  }
  if (!workId) return null;
  const work = (await getJson(`https://openlibrary.org/works/${workId}.json`)) as { description?: unknown; subjects?: unknown };
  return { id: workId, description: cleanDescription(work.description), subjects: work.subjects };
}

async function googleDescription(book: DetailsRow): Promise<string | null> {
  const ask = async (search: Record<string, string>) => {
    const params = new URLSearchParams({ ...search, maxResults: "3", printType: "books", fields: "items(volumeInfo(title,description))" });
    const key = process.env.GOOGLE_BOOKS_API_KEY;
    if (key) params.set("key", key);
    const json = (await getJson(`https://www.googleapis.com/books/v1/volumes?${params}`)) as {
      items?: { volumeInfo?: { title?: unknown; description?: unknown } }[];
    };
    return (json.items ?? []).flatMap(({ volumeInfo }) => {
      const text = cleanDescription(volumeInfo?.description);
      return text && isEnglish(text) ? [{ title: String(volumeInfo?.title ?? ""), text }] : [];
    });
  };
  const byName = { q: `intitle:${book.title}${book.authors[0] ? ` inauthor:${book.authors[0]}` : ""}`, langRestrict: "en" };
  if (!book.isbn13) return (await ask(byName))[0]?.text ?? null;
  const [exact] = await ask({ q: `isbn:${book.isbn13}` });
  if (exact) return exact.text;
  // The ISBN can be a translation's. An English edition has another, so it goes by its name.
  return (await ask(byName)).find((found) => sameTitle(found.title, book.title))?.text ?? null;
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
 * A description in English, from the first catalog that has one: Open Library's work, its
 * editions (the work's own text can be in any language), then Google Books. `answered` is
 * false when Open Library knows the book and couldn't be reached, or nobody could.
 */
async function findDescription(book: DetailsRow) {
  const work = await attempt(() => openLibraryWork(book), "Open Library work");
  if (work?.description && isEnglish(work.description)) return { text: work.description, source: "open_library" as const, answered: true, work };

  const editions = work
    ? await attempt(
        async () => ({ text: editionDescription(await getJson(`https://openlibrary.org/works/${work.id}/editions.json?limit=200`), book.isbn13) }),
        "Open Library editions",
      )
    : null;
  if (editions?.text) return { text: editions.text, source: "open_library" as const, answered: true, work };

  const google = await attempt(async () => ({ text: await googleDescription(book) }), "Google Books description");
  const known = /^OL\d+W$/.test(book.open_library_id ?? "");
  const answered = editions !== null || (!known && (google !== null || (!book.open_library_id && !book.isbn13)));
  return { text: google?.text ?? null, source: google?.text ? ("google_books" as const) : null, answered, work };
}

/**
 * What the book page says about the book itself: description (in English), genres, year and pages.
 * The first visit looks the description (and genres) up and the server saves them on the catalog row;
 * later visits read the row. Never throws: an unreachable catalog just means no description
 * this time, and the next visit tries again. The audiobook is looked up beside it, and waited on
 * for a moment, so a book nobody has opened before shows its length the first time.
 */
export async function loadBookDetails(supabase: SupabaseClient, bookId: string): Promise<BookDetails | null> {
  let { data: book, error } = await supabase
    .from("books")
    .select(`${BASE}, description_source, details_checked_at, subjects, subjects_checked_at, audible_asin, comic_kind, audio_chapters_source, audio_chapters_checked_at`)
    .eq("id", bookId)
    .maybeSingle<DetailsRow>();
  // Before the book-page migration has run there are no "checked" columns: show what's stored.
  const migrated = !error;
  if (error) ({ data: book, error } = await supabase.from("books").select(BASE).eq("id", bookId).maybeSingle<DetailsRow>());
  if (!book) return null;

  let description = book.description;
  let source = book.description_source ?? null;
  let subjects = book.subjects ?? [];
  const audio =
    migrated && !subjects.includes(COMICS_GENRE) && audioLookupDue(book)
      ? lookUpAudio({ id: book.id, title: book.title, authors: book.authors, audible_asin: book.audible_asin ?? null })
      : null;
  // It finishes even when the page doesn't wait for all of it.
  if (audio) after(() => audio);
  const audioWait = audio ? inTime(audio, AUDIO_WAIT_MS, "late" as const) : null;

  // Saved before the language was checked, or taken over from a joined entry: look again.
  const foreign = description !== null && source !== null && !isEnglish(description) ? description : null;
  if (foreign !== null) description = source = null;

  if (migrated && !description && (foreign !== null || !book.details_checked_at)) {
    const { text, source: from, answered, work } = await findDescription(book);
    description = text;
    source = from;
    // Only remember "nothing found" when a catalog actually answered.
    if (description || answered) {
      const answer = { p_book: book.id, p_description: description, p_source: source };
      if (foreign !== null) await saveToCatalog("replace_book_description", { ...answer, p_was: foreign });
      else await saveToCatalog("set_book_details", answer);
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

  const audioFound = await audioWait;
  let audioSeconds = book.audio_seconds;
  if (audioFound === true) {
    const { data: now } = await supabase.from("books").select("audio_seconds").eq("id", book.id).maybeSingle<{ audio_seconds: number | null }>();
    audioSeconds = now?.audio_seconds ?? audioSeconds;
  }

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
    audioSeconds,
    audioLookup: audioFound === "late" ? "late" : audioFound ? "found" : null,
    awards: awardsOf(book),
  };
}

/** How many chapters the book has ("41 chapters": credits and part headings left out). */
export async function loadChapterCount(supabase: SupabaseClient, bookId: string): Promise<number | null> {
  const [{ data: rows }, { data: book }] = await Promise.all([
    supabase.from("book_chapters").select("kind, title, start_percent, start_seconds").eq("book_id", bookId).order("idx"),
    supabase.from("books").select("audio_seconds").eq("id", bookId).maybeSingle<{ audio_seconds: number | null }>(),
  ]);
  const all = (rows ?? []) as { kind: string; title: string; start_percent: number | string | null; start_seconds: number | null }[];
  const chapters = mergeChapters({
    text: all.filter((r) => r.kind === "text").map((r) => ({ title: r.title, startPercent: Number(r.start_percent) })),
    audio: all.filter((r) => r.kind === "audio").map((r) => ({ title: r.title, startSeconds: r.start_seconds ?? 0 })),
    audioSeconds: book?.audio_seconds ?? null,
  });
  return chapterCount(chapters.map((c) => c.title));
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

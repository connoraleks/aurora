import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { classicsToTry, type FreeBook, type LibraryAddError, type LibraryCopy } from "@/domain/club-library";
import { sameTitle } from "@/domain/get-a-copy";
import { catalogMatches, searchFreeBooks, SearchUnavailableError } from "@/lib/book-search";
import { ensureFreeEdition } from "@/lib/book-sources";
import { candidateSchema, upsertCandidate } from "@/lib/catalog-add";
import { BOOK_CARD_COLUMNS, CLUB_LIBRARY_COLUMNS, CLUB_LIBRARY_COPY_COLUMNS, CLUB_LIBRARY_LATEST_COLUMNS } from "@/lib/reads";
import { createClient } from "@/lib/supabase/server";

/** A free book in a club's library. */
export interface ClubLibraryBook {
  book_id: string;
  added_by: string | null;
  created_at: string;
  book: {
    id: string;
    title: string;
    authors: string[];
    cover_url: string | null;
    published_year: number | null;
    standard_ebooks_id: string | null;
    /** Where the iPhone app downloads the ebook from in one tap, when we know it. */
    gutenberg_id: string | null;
    librivox_id: string | null;
  };
}

/** The free books in a club's library, newest first. Empty before its migration is live. */
export async function getClubLibrary(clubId: string): Promise<ClubLibraryBook[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("club_library_books")
    .select(CLUB_LIBRARY_COLUMNS)
    .eq("club_id", clubId)
    .order("created_at", { ascending: false })
    .limit(200);
  if (error) return [];
  return (data as unknown as (Omit<ClubLibraryBook, "book"> & { book: ClubLibraryBook["book"] | null })[]).filter((r): r is ClubLibraryBook => !!r.book);
}

/** The club page's row: how many free books there are and the latest. */
export async function getClubLibraryLatest(clubId: string): Promise<{ count: number; latest: { title: string; addedBy: string | null } | null }> {
  const supabase = await createClient();
  const { data, count, error } = await supabase
    .from("club_library_books")
    .select(CLUB_LIBRARY_LATEST_COLUMNS, { count: "exact" })
    .eq("club_id", clubId)
    .order("created_at", { ascending: false })
    .limit(1);
  const row = (error ? null : (data?.[0] ?? null)) as { added_by: string | null; book: { title: string } | null } | null;
  return { count: count ?? 0, latest: row?.book ? { title: row.book.title, addedBy: row.added_by } : null };
}

/** Where the club's members are in these books. RLS leaves out private readers and private books. */
export async function getLibraryCopies(bookIds: string[], memberIds: string[]): Promise<LibraryCopy[]> {
  if (!bookIds.length || !memberIds.length) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("user_books").select(CLUB_LIBRARY_COPY_COLUMNS).in("book_id", bookIds).in("user_id", memberIds).limit(1000);
  return ((data ?? []) as LibraryCopy[]).map((c) => ({ ...c, progress_percent: Number(c.progress_percent) }));
}

/** What's in the library already, to mark it in the list. */
async function libraryTitles(supabase: SupabaseClient, clubId: string): Promise<{ id: string; title: string }[]> {
  const { data } = await supabase.from("club_library_books").select("book:books(id, title)").eq("club_id", clubId).limit(200);
  return ((data ?? []) as unknown as { book: { id: string; title: string } | null }[]).flatMap((r) => (r.book ? [r.book] : []));
}

/**
 * "Add a free book": free books matching what was typed, or a few classics the club doesn't have
 * yet when nothing is. Throws SearchUnavailableError when the search can't be reached.
 */
export async function findFreeBooks(supabase: SupabaseClient, clubId: string, query: string, lang: string): Promise<FreeBook[]> {
  const shelf = await libraryTitles(supabase, clubId);
  if (query.trim().length < 2) return suggestedBooks(supabase, shelf);

  const found = await searchFreeBooks(query, lang);
  const matches = new Map((await catalogMatches(supabase, found.map((f) => f.candidate))).map((m) => [m.idx, m.book_id]));
  const ids = new Set(shelf.map((b) => b.id));
  // A book somebody has already may have an edition here that Open Library's search leaves out.
  type Row = { id: string; standard_ebooks_id: string | null; librivox_id: string | null };
  const { data } = matches.size
    ? await supabase.from("books").select("id, standard_ebooks_id, librivox_id").in("id", [...new Set(matches.values())])
    : { data: [] };
  const editions = new Map(((data ?? []) as Row[]).map((b) => [b.id, b]));
  return found.map(({ candidate, sources }, i) => {
    const bookId = matches.get(i) ?? null;
    const known = bookId ? editions.get(bookId) : undefined;
    return {
      bookId,
      title: candidate.title,
      authors: candidate.authors,
      coverUrl: candidate.coverUrl,
      publishedYear: candidate.publishedYear,
      ebook: !!(sources.standardEbooksId ?? known?.standard_ebooks_id),
      audiobook: !!(sources.librivoxId ?? known?.librivox_id),
      inLibrary: !!bookId && ids.has(bookId),
      candidate,
    };
  });
}

async function suggestedBooks(supabase: SupabaseClient, shelf: { id: string; title: string }[]): Promise<FreeBook[]> {
  const classics = classicsToTry(shelf.map((b) => b.title));
  if (!classics.length) return [];
  // The ones someone added before have a cover here; the rest find theirs as they're added.
  const { data } = await supabase
    .from("books")
    .select(`${BOOK_CARD_COLUMNS}, published_year`)
    .in("title", classics.map((c) => c.title))
    .is("comic_kind", null)
    .is("merged_into", null)
    .limit(100);
  type Row = { id: string; title: string; authors: string[]; cover_url: string | null; published_year: number | null };
  const surname = (name: string) => name.split(" ").pop()?.toLowerCase();
  return classics.map((c) => {
    const row = ((data ?? []) as unknown as Row[]).find((b) => sameTitle(b.title, c.title) && surname(b.authors[0] ?? "") === surname(c.author));
    return {
      bookId: row?.id ?? null,
      title: c.title,
      authors: [c.author],
      coverUrl: row?.cover_url ?? null,
      publishedYear: row?.published_year ?? null,
      ebook: true,
      audiobook: true,
      inLibrary: false,
      candidate: row
        ? null
        : { title: c.title, subtitle: null, authors: [c.author], coverUrl: null, publishedYear: null, pageCount: null, isbn13: null, openLibraryId: null, googleBooksId: null },
    };
  });
}

/** What puts a book in the library: its catalog id, or a result of findFreeBooks. */
export const libraryAddSchema = z.union([z.object({ bookId: z.uuid() }), z.object({ candidate: candidateSchema })]);

/**
 * Puts a free book in a club's library, as the signed-in reader: the database checks they're in the
 * club and that the book is free. Adding one that's there already is fine.
 */
export async function addToClubLibrary(
  supabase: SupabaseClient,
  clubId: string,
  book: z.infer<typeof libraryAddSchema>,
  lang: string,
): Promise<{ bookId: string } | { error: LibraryAddError }> {
  let bookId: string | null;
  if ("bookId" in book) bookId = book.bookId;
  else {
    let { candidate } = book;
    // One of the classics, by name only: find its real entry first, so it lands on the one
    // everybody has, with a cover.
    if (!candidate.openLibraryId && !candidate.isbn13 && !candidate.googleBooksId) {
      try {
        const found = await searchFreeBooks(`${candidate.title} ${candidate.authors[0] ?? ""}`, lang);
        const match = found.find((f) => sameTitle(f.candidate.title, candidate.title)) ?? found.find((f) => startsAlike(f.candidate.title, candidate.title));
        if (!match) return { error: "not_free" };
        candidate = match.candidate;
      } catch (error) {
        if (error instanceof SearchUnavailableError) return { error: "unreachable" };
        throw error;
      }
    }
    bookId = await upsertCandidate(supabase, candidate);
  }
  if (!bookId) return { error: "failed" };

  const free = await ensureFreeEdition(supabase, bookId);
  if (free !== "free") return { error: free };

  const { error } = await supabase.from("club_library_books").insert({ club_id: clubId, book_id: bookId });
  // 23505: it's in the library already.
  if (!error || error.code === "23505") return { bookId };
  if (error.message.includes("club_library_full")) return { error: "full" };
  console.warn("Adding to a club's library failed", error.message);
  return { error: "failed" };
}

/** "Frankenstein; or, The Modern Prometheus" is the Frankenstein that was asked for. */
const startsAlike = (found: string, asked: string) => sameTitle(found.split(/[;,]/)[0], asked);

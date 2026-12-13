import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { cache } from "react";
import { getACopy, NO_SOURCES, sameTitle, sourcesFromOpenLibrary, type BookSources, type GetACopy } from "@/domain/get-a-copy";
import { openLibraryJson } from "@/lib/open-library";
import { createClient } from "@/lib/supabase/server";

const TIMEOUT_MS = 5000;
const FIELDS = "key,title,publisher,id_project_gutenberg,id_standard_ebooks,id_librivox,editions,editions.publisher";

interface SourcesRow {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
  open_library_id: string | null;
  comic_kind?: string | null;
  publishers?: string[] | null;
  gutenberg_id?: string | null;
  standard_ebooks_id?: string | null;
  librivox_id?: string | null;
  sources_checked_at?: string | null;
}

const BASE = "id, title, authors, isbn13, open_library_id";

async function firstResult(q: string): Promise<Record<string, unknown> | null> {
  const url = `https://openlibrary.org/search.json?q=${encodeURIComponent(q)}&fields=${FIELDS}&limit=1`;
  const json = (await openLibraryJson(url, { timeoutMs: TIMEOUT_MS })) as { docs?: unknown[] };
  const doc = json.docs?.[0];
  return doc && typeof doc === "object" ? (doc as Record<string, unknown>) : null;
}

const quoted = (text: string) => `"${text.replace(/["\\]/g, " ").trim()}"`;

/**
 * One Open Library search answers everything: the free editions of the work and who
 * publishes this edition. By ISBN when we have one (that names the edition), then by the
 * work, then by title and author. Throws when Open Library can't be reached.
 */
async function lookUp(book: SourcesRow): Promise<BookSources> {
  if (book.isbn13) {
    const doc = await firstResult(`isbn:${book.isbn13}`);
    if (doc) return sourcesFromOpenLibrary(doc);
  }
  if (book.open_library_id && /^OL\d+W$/.test(book.open_library_id)) {
    const doc = await firstResult(`key:/works/${book.open_library_id}`);
    if (doc) return sourcesFromOpenLibrary(doc);
  }
  const author = book.authors[0];
  const doc = await firstResult(`title:${quoted(book.title)}${author ? ` author:${quoted(author)}` : ""}`);
  // A search by words can land on another book: only trust one with this book's title.
  if (doc && typeof doc.title === "string" && sameTitle(doc.title, book.title)) return sourcesFromOpenLibrary(doc);
  return NO_SOURCES;
}

export interface GetACopyResult {
  card: GetACopy | null;
  /** False while Open Library hasn't answered for this book yet: the next visit asks again. */
  settled: boolean;
}

/**
 * The "Get a copy" card for a book. The first visit asks Open Library for the book's free
 * editions and publisher and saves them on the catalog row; later visits read the row.
 * Never throws: with Open Library unreachable the card still lists the stores.
 */
export async function loadGetACopy(supabase: SupabaseClient, bookId: string): Promise<GetACopyResult | null> {
  let { data: book, error } = await supabase
    .from("books")
    .select(`${BASE}, comic_kind, publishers, gutenberg_id, standard_ebooks_id, librivox_id, sources_checked_at`)
    .eq("id", bookId)
    .maybeSingle<SourcesRow>();
  // Before the migration has run there are no source columns: the stores still work.
  const migrated = !error;
  if (error) ({ data: book, error } = await supabase.from("books").select(BASE).eq("id", bookId).maybeSingle<SourcesRow>());
  if (!book) return null;
  if (book.comic_kind) return { card: null, settled: true };

  let sources: BookSources = {
    publishers: book.publishers ?? [],
    gutenbergId: book.gutenberg_id ?? null,
    standardEbooksId: book.standard_ebooks_id ?? null,
    librivoxId: book.librivox_id ?? null,
  };
  let settled = !migrated || !!book.sources_checked_at;

  if (migrated && !book.sources_checked_at) {
    try {
      sources = await lookUp(book);
      settled = true;
      await supabase.rpc("set_book_sources", {
        p_book: book.id,
        p_publishers: sources.publishers,
        p_gutenberg: sources.gutenbergId,
        p_standard_ebooks: sources.standardEbooksId,
        p_librivox: sources.librivoxId,
      });
    } catch (error) {
      console.warn("Get a copy: Open Library lookup failed", error);
    }
  }

  return { card: getACopy({ title: book.title, authors: book.authors }, sources), settled };
}

/** One lookup per request for the book page's card. */
export const getBookCopies = cache(async (bookId: string) => loadGetACopy(await createClient(), bookId));

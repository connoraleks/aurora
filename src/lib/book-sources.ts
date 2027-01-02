import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { cache } from "react";
import {
  appleBooksIdFrom,
  appleBooksSearch,
  getACopy,
  librivoxIdFrom,
  librivoxSearch,
  NO_SOURCES,
  sameTitle,
  sourcesFromOpenLibrary,
  type BookSources,
  type GetACopy,
} from "@/domain/get-a-copy";
import { referralIdsFrom, type ReferralContext } from "@/domain/referrals";
import { saveToCatalog } from "@/lib/catalog-writes";
import { catalogUserAgent, openLibraryJson } from "@/lib/open-library";
import { findPrintIsbn } from "@/lib/print-edition";
import { createClient } from "@/lib/supabase/server";

const TIMEOUT_MS = 5000;
const APPLE_TIMEOUT_MS = 4000;
const LIBRIVOX_TIMEOUT_MS = 4000;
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
  apple_books_id?: string | null;
  apple_books_checked_at?: string | null;
}

const BASE = "id, title, authors, isbn13, open_library_id";
const SOURCES = `${BASE}, comic_kind, publishers, gutenberg_id, standard_ebooks_id, librivox_id, sources_checked_at`;
const APPLE = `${SOURCES}, apple_books_id, apple_books_checked_at`;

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

/**
 * Apple Books has no search page to link to, so its link needs the book's id there. Apple's
 * search (the one it offers sites for linking to its stores) finds it by title and author.
 * Throws when Apple can't be reached, so the next visit asks again.
 */
async function lookUpAppleBooks(book: SourcesRow): Promise<string | null> {
  const res = await fetch(appleBooksSearch(book.title, book.authors), {
    signal: AbortSignal.timeout(APPLE_TIMEOUT_MS),
    headers: { Accept: "application/json" },
    cache: "no-store",
  });
  if (!res.ok) throw new Error(`Apple's search responded ${res.status}`);
  return appleBooksIdFrom(await res.json(), book);
}

/** The book's audiobook on LibriVox, from its own list. Null when it has none or can't be reached: the ebook doesn't wait for it. */
async function lookUpLibrivox(book: Pick<SourcesRow, "title" | "authors">): Promise<string | null> {
  try {
    const res = await fetch(librivoxSearch(book.title), {
      signal: AbortSignal.timeout(LIBRIVOX_TIMEOUT_MS),
      headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
      next: { revalidate: 86_400 },
    });
    // Its answer for "no such audiobook".
    if (res.status === 404) return null;
    if (!res.ok) throw new Error(`LibriVox responded ${res.status}`);
    return librivoxIdFrom(await res.json(), book);
  } catch (error) {
    console.warn("LibriVox lookup failed", error);
    return null;
  }
}

/**
 * Makes sure we know where a book can be had for free, before it goes in a club's library. Only
 * Standard Ebooks and LibriVox count: both only take books that are out of copyright in the US.
 * Asks again when the first lookup found neither, or only the ebook, since both keep adding
 * books and Open Library knows only part of LibriVox's list.
 */
export async function ensureFreeEdition(supabase: SupabaseClient, bookId: string): Promise<"free" | "not_free" | "unreachable"> {
  const { data: book, error } = await supabase.from("books").select(SOURCES).eq("id", bookId).maybeSingle<SourcesRow>();
  if (error || !book) return "unreachable";
  if (book.comic_kind) return "not_free";
  const known = { standardEbooks: book.standard_ebooks_id ?? null, librivox: book.librivox_id ?? null };
  if (known.standardEbooks && known.librivox) return "free";

  let ebook = known.standardEbooks;
  let audiobook = known.librivox;
  let unreachable = false;
  if (!ebook) {
    try {
      const found = await lookUp(book);
      ebook = found.standardEbooksId;
      audiobook ??= found.librivoxId;
      // The first time anyone asked about this book: keep the rest of the answer too.
      if (!book.sources_checked_at) await saveSources(book.id, found);
    } catch (reason) {
      console.warn("Club library: Open Library lookup failed", reason);
      unreachable = true;
    }
  }
  audiobook ??= await lookUpLibrivox(book);

  if (ebook !== known.standardEbooks || audiobook !== known.librivox) {
    const saved = await saveToCatalog("add_free_editions", { p_book: book.id, p_standard_ebooks: ebook, p_librivox: audiobook });
    // The database only takes a book whose free edition it knows.
    if (!saved && !known.standardEbooks && !known.librivox) return "unreachable";
  }
  if (ebook || audiobook) return "free";
  return unreachable ? "unreachable" : "not_free";
}

const saveSources = (bookId: string, sources: BookSources) =>
  saveToCatalog("set_book_sources", {
    p_book: bookId,
    p_publishers: sources.publishers,
    p_gutenberg: sources.gutenbergId,
    p_standard_ebooks: sources.standardEbooksId,
    p_librivox: sources.librivoxId,
  });

export interface GetACopyResult {
  card: GetACopy | null;
  /** False while an outside catalog hasn't answered for this book yet: the next visit asks again. */
  settled: boolean;
}

/** Reads the book with as many of the card's columns as the database has so far. */
async function readBook(supabase: SupabaseClient, bookId: string) {
  for (const [columns, level] of [
    [APPLE, 2],
    [SOURCES, 1],
    [BASE, 0],
  ] as const) {
    const { data, error } = await supabase.from("books").select(columns).eq("id", bookId).maybeSingle<SourcesRow>();
    // An error here means a migration hasn't run yet: the stores still work without its columns.
    if (!error) return { book: data, level };
  }
  return { book: null, level: 0 };
}

/**
 * The "Get a copy" card for a book. The first visit asks Open Library for the book's free
 * editions and publisher, and Apple for its Apple Books page, and the server saves the answers
 * on the catalog row; later visits read the row. Never throws: with both unreachable the card
 * still lists the stores it can link to by search.
 */
export async function loadGetACopy(
  supabase: SupabaseClient,
  bookId: string,
  surface: ReferralContext["surface"] = "web",
  /** `print`: also one printed edition, for an app that shows no other shop. Only on the US store. */
  { catalogDownloads, print = false }: { catalogDownloads?: boolean; print?: boolean } = {},
): Promise<GetACopyResult | null> {
  const { book, level } = await readBook(supabase, bookId);
  if (!book) return null;
  if (book.comic_kind) return { card: null, settled: true };

  const saved: BookSources = {
    publishers: book.publishers ?? [],
    gutenbergId: book.gutenberg_id ?? null,
    standardEbooksId: book.standard_ebooks_id ?? null,
    librivoxId: book.librivox_id ?? null,
    appleBooksId: book.apple_books_id ?? null,
  };
  const askOpenLibrary = level >= 1 && !book.sources_checked_at;
  const askApple = level >= 2 && !book.apple_books_checked_at;

  // All at once: a reader is waiting, and none needs another's answer.
  const [found, appleBooksId, printIsbn] = await Promise.all([
    askOpenLibrary ? findSources(book) : null,
    askApple ? findAppleBooks(book) : undefined,
    print && surface === "app_us" ? findPrintIsbn(book) : null,
  ]);
  const sources: BookSources = {
    ...(found ?? saved),
    appleBooksId: appleBooksId === undefined ? saved.appleBooksId : appleBooksId,
  };
  const settled = (!askOpenLibrary || found !== null) && (!askApple || appleBooksId !== undefined) && printIsbn !== undefined;

  const referrals: ReferralContext = { ids: referralIdsFrom(process.env), surface };
  try {
    return { card: getACopy({ title: book.title, authors: book.authors, isbn13: book.isbn13 }, sources, referrals, { catalogDownloads, printIsbn }), settled };
  } catch (error) {
    // One odd title mustn't break the whole book page.
    console.error("Get a copy: couldn't build the card", error);
    return { card: null, settled };
  }
}

/** Looks the book up on Open Library and saves what it found. Null when it couldn't be reached. */
async function findSources(book: SourcesRow): Promise<BookSources | null> {
  try {
    let sources = await lookUp(book);
    // A classic with a free ebook usually has an audiobook too, whether or not Open Library lists it.
    if (!sources.librivoxId && (sources.standardEbooksId || sources.gutenbergId)) {
      sources = { ...sources, librivoxId: await lookUpLibrivox(book) };
    }
    await saveSources(book.id, sources);
    return sources;
  } catch (error) {
    console.warn("Get a copy: Open Library lookup failed", error);
    return null;
  }
}

/** The book's Apple Books id (null when Apple doesn't have it), saved. Undefined when Apple couldn't be reached. */
async function findAppleBooks(book: SourcesRow): Promise<string | null | undefined> {
  try {
    const id = await lookUpAppleBooks(book);
    await saveToCatalog("set_book_apple_books", { p_book: book.id, p_apple_books: id });
    return id;
  } catch (error) {
    console.warn("Get a copy: Apple Books lookup failed", error);
    return undefined;
  }
}

/** One lookup per request for the book page's card. */
export const getBookCopies = cache(async (bookId: string) => loadGetACopy(await createClient(), bookId));

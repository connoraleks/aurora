import "server-only";

import { after } from "next/server";
import { isoLanguage } from "@/domain/covers";
import { inTime, pause } from "@/domain/wait";
import { workForReader } from "@/lib/covers";
import type { SupabaseClient } from "@supabase/supabase-js";
import {
  addHardcoverReaders,
  candidateKeys,
  cleanSearchResults,
  correctedQuery,
  indexQueryKey,
  interleaveCandidates,
  openLibraryPopularity,
  parseGoogleBooks,
  parseOpenLibrary,
  parseTitleIndexRows,
  prefixQuery,
  searchCacheKey,
  tagKnownBooks,
  titleIndexRows,
  toIsbn13,
  wholeWordMatch,
  type BookCandidate,
  type KnownBook,
  type Popularity,
} from "@/domain/book-search";
import { sourcesFromOpenLibrary, type BookSources } from "@/domain/get-a-copy";
import { hardcoverBookSearch } from "@/lib/hardcover-search";
import { catalogUserAgent, inBackground, openLibraryJson } from "@/lib/open-library";
import { createAdminClient } from "@/lib/supabase/admin";

const TIMEOUT_MS = 6000;
// Not the work's `isbn` field: it lists every ISBN of every edition (40 KB for 24 results) and
// made a search for "doctor" take 4.9s instead of 1.8s. The edition's own ISBN is enough,
// except when an ISBN is what was typed.
const OPEN_LIBRARY_FIELDS =
  "key,title,subtitle,author_name,first_publish_year,cover_i,number_of_pages_median," +
  // How many readers shelved the work: ranks the well-known book first and spots stray copies.
  "edition_count,readinglog_count," +
  "editions,editions.key,editions.title,editions.subtitle,editions.cover_i,editions.language,editions.isbn,editions.publisher";

async function getJson(url: string, timeoutMs = TIMEOUT_MS): Promise<unknown> {
  // Open Library requests take their turn (see open-library.ts); Google Books has its own key.
  if (new URL(url).host === "openlibrary.org") return openLibraryJson(url, { timeoutMs });
  const res = await fetch(url, {
    signal: AbortSignal.timeout(timeoutMs),
    headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
    // Book metadata barely changes; cache identical searches for a day.
    next: { revalidate: 86_400 },
  });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

/** Looks up which raw results are already in Book Worms (see knownBooks). */
type KnownLookup = (candidates: readonly BookCandidate[]) => Promise<Map<string, KnownBook>>;

/** What turns an answer everybody shares into this reader's: see asReaderSees. */
interface ForReader {
  known?: KnownLookup;
  /** Gives the results, in place, the cover each has in a library (wearLibraryCovers). */
  covers?: (results: BookCandidate[]) => Promise<void>;
}

async function openLibrarySearch(q: string, limit: number, lang: string, timeoutMs = TIMEOUT_MS) {
  // Ask for more than we show: summaries and stray copies are removed before the cut.
  const fields = toIsbn13(q) ? `${OPEN_LIBRARY_FIELDS},isbn` : OPEN_LIBRARY_FIELDS;
  const params = new URLSearchParams({ q, limit: String(Math.min(24, limit * 2)), fields, lang: isoLanguage(lang) });
  const json = await getJson(`https://openlibrary.org/search.json?${params}`, timeoutMs);
  return { results: parseOpenLibrary(json, lang), popularity: openLibraryPopularity(json) };
}

/** Open Library turned the query down (HTTP 4xx other than 429): the same query fails again. */
function refusedQuery(error: unknown): boolean {
  const status = /responded (\d{3})/.exec(error instanceof Error ? error.message : "")?.[1];
  return !!status && status.startsWith("4") && status !== "429";
}

/** Every catalog failed, so "no results" would be a lie: the caller should say search is down. */
export class SearchUnavailableError extends Error {}

// The as-you-type search runs beside the exact one and may not hold the answer up for long.
const PREFIX_MS = 3500;
const PREFIX_GRACE_MS = 150;
// One more try at the exact search when it failed quickly.
const RETRY_WITHIN_MS = 2500;
const RETRY_MS = 4000;

/**
 * Search Open Library first (free, no key) and fall back to Google Books, as the old app did.
 * Set GOOGLE_BOOKS_API_KEY to give Google Books its own quota; without it the shared
 * anonymous quota is often exhausted.
 *
 * Results are cross-checked before they're shown (cleanSearchResults): against Hardcover's
 * search (which book readers actually shelve, and what a typo meant) and, with `known`,
 * against the books the reader, their friends and clubs already have.
 */
export async function searchBooks(
  query: string,
  limit = 12,
  lang = "eng",
  options: { enrich?: boolean; crossCheck?: boolean; saved?: boolean; refresh?: boolean } & ForReader = {},
): Promise<BookCandidate[]> {
  let q = query.trim().slice(0, 200);
  if (q.length < 2) return [];

  // Answered before (by anyone): show that at once. The catalog takes a second or more.
  const tagged = (list: BookCandidate[]) => asReaderSees(list, options);
  const cacheKey = options.saved && !toIsbn13(q) ? searchCacheKey(query, lang) : null;
  if (cacheKey && !options.refresh) {
    const hit = await readSavedSearch(cacheKey);
    if (hit) {
      if (hit.stale) {
        try {
          after(() => searchBooks(query, limit, lang, { saved: true, refresh: true }).catch(() => null));
        } catch {
          // Not in a request.
        }
      }
      return tagged(hit.results.slice(0, limit));
    }
  }

  // Alongside the catalog search, not after it.
  const hardcover = options.crossCheck === false ? Promise.resolve([]) : hardcoverBookSearch(q);

  // Catalogs match whole words, so a half-typed last word ("doctor slee") finds nothing. Ask
  // again with it as the start of a word, alongside the exact search.
  const wild = options.crossCheck === false ? null : prefixQuery(query.slice(0, 200));
  const asTyped = wild ? openLibrarySearch(wild, limit, lang, PREFIX_MS).catch(() => null) : Promise.resolve(null);

  let results: BookCandidate[] = [];
  let popularity = new Map<string, Popularity>();
  let catalogDown = false;
  const started = Date.now();
  try {
    ({ results, popularity } = await openLibrarySearch(q, limit, lang));
  } catch (error) {
    console.warn("Open Library search failed", q, error);
    try {
      // A dropped connection comes back fast and usually works the second time; after a slow
      // failure there's no time left to ask again. A 4xx is Open Library refusing the query
      // itself ("the", "th": too short or only small words), so asking again can't help.
      if (Date.now() - started > RETRY_WITHIN_MS || refusedQuery(error)) throw error;
      await pause(250);
      ({ results, popularity } = await openLibrarySearch(q, limit, lang, RETRY_MS));
    } catch {
      catalogDown = true;
    }
  }
  // With real matches in hand, the as-you-type search only gets a moment more. Matching the
  // last word only as the start of a longer one isn't a real match while it may be half-typed.
  const prefixed = wholeWordMatch(q, results, popularity)
    ? await inTime(asTyped, PREFIX_GRACE_MS, null)
    : await asTyped;
  if (prefixed?.results.length) {
    catalogDown = false;
    results = interleaveCandidates(results, prefixed.results);
    popularity = new Map([...prefixed.popularity, ...popularity]);
  }

  const hits = await hardcover;
  // Nothing matched what was typed ("hary poter"): search again for what Hardcover thinks was meant.
  const meant = correctedQuery(q, results, popularity, hits);
  if (meant) {
    try {
      const again = await openLibrarySearch(meant, limit, lang);
      if (again.results.length) {
        ({ results, popularity } = again);
        q = meant;
      }
    } catch (error) {
      console.warn("Open Library search failed", error);
    }
  }

  if (results.length < 3) {
    try {
      const params = new URLSearchParams({
        q,
        maxResults: String(Math.min(limit, 20)),
        printType: "books",
        langRestrict: isoLanguage(lang),
      });
      const key = process.env.GOOGLE_BOOKS_API_KEY;
      if (key) params.set("key", key);
      results.push(...parseGoogleBooks(await getJson(`https://www.googleapis.com/books/v1/volumes?${params}`), lang));
    } catch (error) {
      console.warn("Google Books search failed", error);
      if (catalogDown && !results.length) {
        // Both catalogs are down: our own index still knows the well-known books.
        const own = options.saved ? await readTitleIndex(query, lang, limit) : [];
        if (own.length) return tagged(own);
        throw new SearchUnavailableError("book catalogs are not responding");
      }
    }
  }

  addHardcoverReaders(results, popularity, hits);
  // Cleaned the same for everyone (so it can be saved); what this reader has is tagged on top.
  const list = cleanSearchResults(q, results, { popularity, limit });
  if (options.enrich === false) return tagged(list);
  const mine = await tagged(list);
  // Nobody waits for what follows. The answer is saved for everyone, then the top results
  // get the same cover and title pick as books on shelves and the answer is saved again, so
  // the next search for the same thing is instant and has the better covers. One request at
  // a time: a burst of lookups per search is what made Open Library throttle us.
  const save = () =>
    inBackground(async () => {
      const keep = !!cacheKey && !catalogDown && list.length > 0;
      if (keep) await writeSavedSearch(cacheKey!, list);
      let changed = false;
      for (const c of list.slice(0, ENRICH)) changed = (await enrich(c, lang)) || changed;
      if (!keep) return;
      if (changed) await writeSavedSearch(cacheKey!, list);
      await writeTitleIndex(titleIndexRows(list, popularity, lang));
      await seedTitleIndex(lang);
    });
  if (options.refresh) await save();
  else {
    try {
      after(save);
    } catch {
      // Not in a request (a script or test): nothing to keep alive.
    }
  }
  return mine;
}

/**
 * The instant half of search-as-you-type: an answer saved earlier, or matches from our own
 * title index (well-known books whose title or author starts with what was typed). Never
 * waits on an outside catalog. `partial` means the full search may know more.
 */
export async function suggestBooks(
  query: string,
  limit = 12,
  lang = "eng",
  options: ForReader = {},
): Promise<{ results: BookCandidate[]; partial: boolean }> {
  const q = query.trim().slice(0, 200);
  if (q.length < 2 || toIsbn13(q)) return { results: [], partial: true };
  const cacheKey = searchCacheKey(query, lang);
  const [hit, own] = await Promise.all([cacheKey ? readSavedSearch(cacheKey) : null, readTitleIndex(query, lang, limit)]);
  if (hit) return { results: await asReaderSees(hit.results.slice(0, limit), options), partial: false };
  // Matches from the index show at once, untagged; the full search tags them a moment later.
  return { results: await asReaderSees(own, { covers: options.covers }), partial: true };
}

/**
 * Results as this reader sees them: tagged when they have the book, and wearing the cover it has
 * in a library, like series and author pages. Both looked up side by side, so the covers add no
 * waiting of their own.
 */
async function asReaderSees(list: BookCandidate[], { known, covers }: ForReader): Promise<BookCandidate[]> {
  if (!list.length) return list;
  const none = new Map<string, KnownBook>();
  const [tags] = await Promise.all([known ? known(list).catch(() => none) : none, covers?.(list)]);
  return tagKnownBooks(list, tags);
}

async function readTitleIndex(query: string, lang: string, limit: number): Promise<BookCandidate[]> {
  const key = indexQueryKey(query);
  const admin = key ? createAdminClient() : null;
  if (!key || !admin) return [];
  try {
    const { data, error } = await admin
      .rpc("suggest_books", { p_key: key, p_lang: lang, p_limit: Math.min(limit, 20) })
      .abortSignal(AbortSignal.timeout(800));
    if (error) throw new Error(error.message);
    return parseTitleIndexRows(data).slice(0, limit);
  } catch (error) {
    console.warn("Title index lookup failed", (error as Error).message);
    return [];
  }
}

async function writeTitleIndex(rows: ReturnType<typeof titleIndexRows>) {
  const admin = rows.length ? createAdminClient() : null;
  if (!admin) return;
  const { error } = await admin.from("book_titles").upsert(
    rows.map((r) => ({ ...r, updated_at: new Date().toISOString() })),
    { onConflict: "key" },
  );
  if (error) console.warn("Adding to the title index failed", error.message);
}

// The catalog's most-read books (about 3,700 with 200 readers or more), added to the index a
// page at a time after searches, so suggestions know the well-known books from the start.
const SEED_KEY = "_seed|popular";
const SEED_PAGES = 38;
const SEED_EVERY_MS = 60_000;
let seeding = false;
let seeded = false;
let lastSeedAt = 0;

async function seedTitleIndex(lang: string) {
  if (seeded || seeding || lang !== "eng" || Date.now() - lastSeedAt < SEED_EVERY_MS) return;
  const admin = createAdminClient();
  if (!admin) return;
  seeding = true;
  try {
    const { data } = await admin.from("book_search_cache").select("results").eq("key", SEED_KEY).maybeSingle();
    const done = Number((data?.results as { page?: unknown } | null)?.page) || 0;
    if (done >= SEED_PAGES) {
      seeded = true;
      return;
    }
    const page = done + 1;
    const params = new URLSearchParams({
      q: "readinglog_count:[200 TO *]",
      sort: "readinglog",
      limit: "100",
      page: String(page),
      // No editions: the plain work rows are a tenth of the size and this runs after searches.
      fields: "key,title,subtitle,author_name,first_publish_year,cover_i,number_of_pages_median,edition_count,readinglog_count",
      lang: isoLanguage(lang),
    });
    const json = await getJson(`https://openlibrary.org/search.json?${params}`, 8000);
    lastSeedAt = Date.now();
    const rows = titleIndexRows(
      parseOpenLibrary(json, lang).filter((c) => c.coverUrl),
      openLibraryPopularity(json),
      lang,
    );
    // One row per key: a page can list a work twice.
    await writeTitleIndex([...new Map(rows.map((r) => [r.key, r])).values()]);
    await admin.from("book_search_cache").upsert({ key: SEED_KEY, results: { page }, fetched_at: new Date().toISOString() });
  } catch (error) {
    console.warn("Seeding the title index failed", (error as Error).message);
  } finally {
    seeding = false;
  }
}

// Saved answers: fresh for a week, then shown once more while a new one is fetched.
const SAVED_FRESH_MS = 7 * 86_400_000;
const SAVED_MAX_MS = 30 * 86_400_000;
const RECENT_MS = 10 * 60_000;
const recent = new Map<string, { at: number; results: BookCandidate[] }>();

function isCandidateList(value: unknown): value is BookCandidate[] {
  return Array.isArray(value) && value.every((c) => c && typeof c === "object" && typeof (c as BookCandidate).title === "string" && Array.isArray((c as BookCandidate).authors));
}

async function readSavedSearch(key: string): Promise<{ results: BookCandidate[]; stale: boolean } | null> {
  const local = recent.get(key);
  if (local && Date.now() - local.at < RECENT_MS) return { results: local.results.map((c) => ({ ...c })), stale: false };
  const admin = createAdminClient();
  if (!admin) return null;
  try {
    const { data } = await admin
      .from("book_search_cache")
      .select("results, fetched_at")
      .eq("key", key)
      .abortSignal(AbortSignal.timeout(800))
      .maybeSingle();
    if (!data || !isCandidateList(data.results) || !data.results.length) return null;
    const age = Date.now() - new Date(data.fetched_at as string).getTime();
    if (!(age < SAVED_MAX_MS)) return null;
    if (age < SAVED_FRESH_MS) remember(key, data.results);
    return { results: data.results, stale: age >= SAVED_FRESH_MS };
  } catch {
    return null;
  }
}

function remember(key: string, results: BookCandidate[]) {
  if (recent.size > 500) recent.clear();
  recent.set(key, { at: Date.now(), results: results.map((c) => ({ ...c })) });
}

async function writeSavedSearch(key: string, results: BookCandidate[]) {
  remember(key, results);
  const admin = createAdminClient();
  if (!admin) {
    console.warn("Book searches aren't being saved: SUPABASE_SECRET_KEY is not set");
    return;
  }
  const { error } = await admin.from("book_search_cache").upsert({ key, results, fetched_at: new Date().toISOString() });
  if (error) console.warn("Saving a book search failed", error.message);
  // Now and then, clear out answers too old to show.
  if (Math.random() < 0.02) {
    await admin.from("book_search_cache").delete().lt("fetched_at", new Date(Date.now() - SAVED_MAX_MS).toISOString());
  }
}

/**
 * The catalog's entry for each of these results that has one (`idx` is its place in the list, at
 * most 50). By id, then by title and author, so another edition of a book lands on the same
 * entry. The same rules decide where it goes when you add it (upsert_book).
 */
export async function catalogMatches(supabase: SupabaseClient, candidates: readonly BookCandidate[]): Promise<{ idx: number; book_id: string }[]> {
  if (!candidates.length) return [];
  const { data } = await supabase.rpc("match_books", {
    p_books: candidates.slice(0, 50).map((c) => ({
      title: c.title,
      subtitle: c.subtitle,
      authors: c.authors,
      pages: c.pageCount,
      open_library_id: c.openLibraryId,
      isbn13: c.isbn13,
      google_books_id: c.googleBooksId,
    })),
  });
  return (data ?? []) as { idx: number; book_id: string }[];
}

/**
 * Free books matching what was typed: Open Library's own search, keeping the ones it knows a
 * Standard Ebooks or LibriVox edition of. Throws SearchUnavailableError when it can't be reached.
 */
export async function searchFreeBooks(query: string, lang = "eng", limit = 12): Promise<{ candidate: BookCandidate; sources: BookSources }[]> {
  const q = query.trim().slice(0, 200);
  if (q.length < 2) return [];
  const fields = `${OPEN_LIBRARY_FIELDS},id_standard_ebooks,id_librivox`;
  const params = new URLSearchParams({ q, limit: "50", fields, lang: isoLanguage(lang) });
  let docs: unknown[];
  try {
    const json = (await getJson(`https://openlibrary.org/search.json?${params}`)) as { docs?: unknown[] } | null;
    docs = Array.isArray(json?.docs) ? json.docs : [];
  } catch (error) {
    if (refusedQuery(error)) return [];
    console.warn("Free book search failed", q, error);
    throw new SearchUnavailableError("Open Library is not responding");
  }
  const seen = new Set<string>();
  const out: { candidate: BookCandidate; sources: BookSources }[] = [];
  for (const doc of docs) {
    const sources = sourcesFromOpenLibrary(doc);
    const key = sources.standardEbooksId ?? sources.librivoxId;
    const [candidate] = key ? parseOpenLibrary({ docs: [doc] }, lang) : [];
    // Two records of one work can both point at the same free edition: the first is the main one.
    if (!key || !candidate || seen.has(key)) continue;
    seen.add(key);
    out.push({ candidate, sources });
    if (out.length === limit) break;
  }
  return out;
}

/**
 * Which of these search results are already in Book Worms, as this reader sees them: on their
 * own shelf, or on the shelf of someone they can see (friends, club members; RLS decides).
 * Keyed as candidateKeys() does. Lets search tag them and keep everyone on the same book.
 */
export async function knownBooks(supabase: SupabaseClient, userId: string, candidates: readonly BookCandidate[]): Promise<Map<string, KnownBook>> {
  const out = new Map<string, KnownBook>();
  const asked = candidates.filter((c) => candidateKeys(c).length).slice(0, 50);
  if (!asked.length) return out;
  const found = await catalogMatches(supabase, asked);
  if (!found.length) return out;

  const { data: shelves } = await supabase
    .from("user_books")
    .select("book_id, user_id, status")
    .in("book_id", [...new Set(found.map((m) => m.book_id))])
    .limit(1000);
  const byBook = new Map<string, KnownBook>();
  for (const row of (shelves ?? []) as { book_id: string; user_id: string; status: string }[]) {
    const k = byBook.get(row.book_id) ?? { shelf: null, readers: 0 };
    if (row.user_id === userId) {
      k.shelf = row.status;
      k.bookId = row.book_id;
    } else k.readers += 1;
    byBook.set(row.book_id, k);
  }
  // Only books someone the reader can see has: a record nobody visible shelved earns no tag.
  for (const m of found) {
    const k = byBook.get(m.book_id);
    if (k) for (const key of candidateKeys(asked[m.idx])) out.set(key, k);
  }
  return out;
}

// The top few results of a search get the same edition pick as books already on shelves, so
// the cover and title you add are the ones you keep. Done after the answer is sent.
const ENRICH = 3;

/** Apply the reader's-language title and best cover to a result. True when something changed. */
async function enrich(c: BookCandidate, lang: string): Promise<boolean> {
  if (!c.openLibraryId) return false;
  const r = await workForReader(c.openLibraryId, lang, c.title).catch(() => null);
  if (!r) return false;
  const before = `${c.title}|${c.coverUrl}|${c.isbn13}`;
  if (r.localTitle) c.title = r.localTitle.slice(0, 500);
  if (r.coverUrl) c.coverUrl = r.coverUrl;
  if (r.isbn13 && !c.isbn13) c.isbn13 = r.isbn13;
  return before !== `${c.title}|${c.coverUrl}|${c.isbn13}`;
}

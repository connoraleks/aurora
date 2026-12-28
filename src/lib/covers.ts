import "server-only";

import { headers } from "next/headers";
import { after } from "next/server";
import { createClient as createSupabaseClient, type SupabaseClient } from "@supabase/supabase-js";
import { publicEnv } from "@/lib/env";
import { toIsbn13 } from "@/domain/book-search";
import {
  coverIdFromUrl,
  coverOptions,
  isoLanguage,
  parseEditions,
  coverUrlForId,
  rankEditions,
  isCleanCover,
  isLibraryScan,
  isPortraitCover,
  isTinyCover,
  otherEditionCovers,
  sameEditionCovers,
  type CoverFacts,
  type Edition,
  type WorkCovers,
  preferredLanguage,
  titleInLanguage,
  titleKey,
  type CoverOption,
} from "@/domain/covers";
import { writeCatalog } from "@/lib/catalog-writes";
import { biggerCopyOf } from "@/lib/cover-art";
import { addEditionReaders } from "@/lib/cover-popularity";
import { fallbackCover } from "@/lib/fallback-cover";
import { catalogUserAgent, inBackground, openLibraryJson } from "@/lib/open-library";
import { createAdminClient } from "@/lib/supabase/admin";
import { isWorkId, keepWorkCover, keptWorkCovers, putOffWorkCover, wantedWorkCovers } from "@/lib/work-covers";

const TIMEOUT_MS = 6000;
const EDITIONS_PAGE = 200;
const HEADERS = { Accept: "application/json", "User-Agent": catalogUserAgent() };

// Open Library requests take their turn (see open-library.ts).
const getJson = (url: string): Promise<unknown> => openLibraryJson(url, { timeoutMs: TIMEOUT_MS });

export interface CoverBook {
  id: string;
  title: string;
  authors: string[];
  isbn13: string | null;
  open_library_id: string | null;
  cover_url: string | null;
}

/** The Open Library work for a book: its id, else its ISBN, else a title + author search. */
async function findWork(book: CoverBook, lang: string): Promise<string | null> {
  if (book.open_library_id && /^OL\d+W$/.test(book.open_library_id)) return book.open_library_id;
  const isbn = toIsbn13(book.isbn13);
  if (isbn) {
    try {
      const edition = (await getJson(`https://openlibrary.org/isbn/${isbn}.json`)) as { works?: { key?: string }[] };
      const key = edition.works?.[0]?.key?.replace("/works/", "");
      if (key && /^OL\d+W$/.test(key)) return key;
    } catch {
      // Not every ISBN is on Open Library; fall through to search.
    }
  }
  const params = new URLSearchParams({
    title: book.title,
    limit: "5",
    fields: "key,title,editions,editions.title",
    lang: isoLanguage(lang),
  });
  if (book.authors[0]) params.set("author", book.authors[0]);
  const json = (await getJson(`https://openlibrary.org/search.json?${params}`)) as {
    docs?: { key?: string; title?: string; editions?: { docs?: { title?: string }[] } }[];
  };
  const want = titleKey(book.title);
  // Match the work's own title or its best edition's (a translation's English title).
  const doc = json.docs?.find((d) =>
    [d.title, d.editions?.docs?.[0]?.title].some((t) => typeof t === "string" && titleKey(t) === want),
  );
  const key = doc?.key?.replace("/works/", "");
  return key && /^OL\d+W$/.test(key) ? key : null;
}

async function loadWork(workId: string) {
  const [work, editions] = await Promise.all([
    getJson(`https://openlibrary.org/works/${workId}.json`) as Promise<{ title?: string; covers?: unknown[] }>,
    getJson(`https://openlibrary.org/works/${workId}/editions.json?limit=${EDITIONS_PAGE}`),
  ]);
  // Every cover the librarians set for the work, main one first.
  const workCovers = Array.isArray(work.covers) ? work.covers.filter((c): c is number => typeof c === "number" && c > 0).slice(0, 20) : [];
  const workCover = workCovers[0] ?? null;
  const title = typeof work.title === "string" ? work.title : "";
  const list = parseEditions(editions);
  // The edition most readers shelved on Hardcover leads (when the app has a Hardcover key).
  await addEditionReaders(list);
  // Classics have more editions than one page holds. When the work's own cover belongs to
  // one we didn't see, keep it in the running as an edition of the work's title.
  const total = (editions as { size?: unknown }).size;
  if (workCover && title && typeof total === "number" && total > EDITIONS_PAGE && !list.some((e) => e.coverId === workCover)) {
    list.push({ key: workId, title, coverId: workCover, languages: [], publisher: null, publishDate: null, format: null, isbn13: null });
  }
  // Works are filed under their original title; use the reader's-language title to judge
  // editions and to show ("Roadside Picnic", not "Пикник на обочине").
  return { title, workCover, workCovers, editions: list };
}

/** A cover's pixel size and where it came from, or null when Open Library can't say. */
async function coverFacts(coverId: number): Promise<CoverFacts | null> {
  try {
    const res = await fetch(`https://covers.openlibrary.org/b/id/${coverId}.json`, {
      signal: AbortSignal.timeout(2500),
      headers: HEADERS,
      // Neither ever changes.
      next: { revalidate: 30 * 86_400 },
    });
    if (!res.ok) return null;
    const json = (await res.json()) as { width?: unknown; height?: unknown; source_url?: unknown };
    if (typeof json.width !== "number" || typeof json.height !== "number") return null;
    return { width: json.width, height: json.height, source: typeof json.source_url === "string" ? json.source_url : null };
  } catch {
    return null;
  }
}

/** How many other pictures of an edition to look at before keeping its library scan or tiny picture. */
const CLEAN_TRIES = 6;
/** How many of the book's other editions to search for a bigger copy of a tiny cover. */
const BIGGER_TRIES = 8;

/** A bigger copy of a tiny cover's art from another edition of the book, or null. */
async function biggerCopy(edition: Edition, facts: CoverFacts, ranked: { e: Edition; score: number }[]): Promise<number | null> {
  const ids = otherEditionCovers(edition, ranked).slice(0, BIGGER_TRIES);
  const known = await Promise.all(ids.map(coverFacts));
  const clean = ids.flatMap((id, i) => {
    const f = known[i];
    return f && isCleanCover(f) ? [{ id, width: f.width, height: f.height }] : [];
  });
  return biggerCopyOf({ id: edition.coverId, width: facts.width, height: facts.height }, clean);
}

/**
 * pickEdition, looking at the pictures too. Covers that aren't book-shaped are skipped: a
 * wraparound scan (front, spine and back in one wide image) looked broken on shelves (The
 * Maze Runner). Checks the best few; a cover whose size Open Library can't tell us is kept.
 * And a scan of a library's copy (The Wise Man's Fear had a "Withdrawn from collection"
 * sticker) gives way to a clean picture of the same edition, when there is one. So does a tiny
 * picture (Golden Son's ebook had 266x400), or else to a bigger copy of the same art from
 * another edition: no phone can sharpen a picture that small into a good one.
 */
async function pickEditionByPicture(editions: Edition[], title: string, lang: string, workCovers: WorkCovers): Promise<Edition | null> {
  for (const l of lang === "eng" ? ["eng"] : [lang, "eng"]) {
    const ranked = rankEditions(editions, title, l, workCovers).filter((r) => r.score >= 0);
    if (!ranked.length) continue;
    for (const { e } of ranked.slice(0, 5)) {
      const facts = await coverFacts(e.coverId);
      if (!isPortraitCover(facts)) continue;
      const tiny = isTinyCover(facts);
      if (!tiny && !isLibraryScan(facts)) return e;
      const others = sameEditionCovers(e, ranked).slice(0, CLEAN_TRIES);
      const clean = (await Promise.all(others.map(coverFacts))).findIndex(isCleanCover);
      if (clean >= 0) return { ...e, coverId: others[clean] };
      const bigger = tiny && facts ? await biggerCopy(e, facts, ranked) : null;
      return bigger === null ? e : { ...e, coverId: bigger };
    }
    return null;
  }
  return null;
}

/** The work's title, cover and ISBN as a reader of `lang` should see them. */
export async function workForReader(workId: string, lang: string, fallbackTitle: string) {
  const work = await loadWork(workId);
  const localTitle = titleInLanguage(work.editions, work.title || fallbackTitle, lang);
  const title = localTitle ?? (work.title || fallbackTitle);
  const edition = await pickEditionByPicture(work.editions, title, lang, work.workCovers);
  return {
    work,
    title,
    /** Set only when the reader's title differs from the work's original title. */
    localTitle,
    edition,
    coverUrl: edition ? coverUrlForId(edition.coverId) : null,
    isbn13: edition?.isbn13 ?? null,
  };
}

interface AutoPick {
  coverUrl: string | null;
  workId: string | null;
  /** The reader's-language title, when the book was saved under the original one. */
  title: string | null;
}

/** The automatic cover (null when nothing is safe), work id and local title for one book. */
export async function autoCover(book: CoverBook, lang: string): Promise<AutoPick> {
  const workId = await findWork(book, lang);
  if (!workId) return { coverUrl: null, workId: null, title: null };
  const r = await workForReader(workId, lang, book.title);
  // Only rename a book still saved under the work's original title.
  const rename = r.localTitle && titleKey(book.title) === titleKey(r.work.title) ? r.localTitle : null;
  return { coverUrl: r.coverUrl, workId, title: rename };
}

/** Every edition cover a reader can pick from, best first. `current` marks the one showing. */
export async function listCoverOptions(book: CoverBook, lang: string): Promise<CoverOption[]> {
  const workId = await findWork(book, lang);
  if (!workId) return [];
  const { work, title, edition } = await workForReader(workId, lang, book.title);
  const options = coverOptions(work.editions, title, lang, work.workCovers, edition);
  const current = coverIdFromUrl(book.cover_url);
  return options.map((o) => ({ ...o, current: current !== null && coverIdFromUrl(o.coverUrl) === current }));
}

// Covers that came from Hardcover are its default (usually the original) cover; keep them.
const KEEP = /^https:\/\/assets\.hardcover\.app\//;

/** The pick made while the book was only a suggestion, so adding it doesn't change its cover. */
async function pickFromSuggestion(book: CoverBook, lang: string): Promise<AutoPick | null> {
  if (!isWorkId(book.open_library_id)) return null;
  const kept = (await keptWorkCovers([book.open_library_id], lang)).get(book.open_library_id);
  if (!kept?.coverUrl) return null;
  const rename = kept.localTitle && titleKey(book.title) === titleKey(kept.workTitle ?? "") ? kept.localTitle : null;
  return { coverUrl: kept.coverUrl, workId: book.open_library_id, title: rename };
}

/**
 * What a cover check saves for one book: the pick its suggestion showed, else Open Library's
 * pick, else (for a book with no cover at all) Hardcover's or Google Books' picture of it.
 * Throws when Open Library can't be reached, so the book isn't marked as checked.
 */
async function lookUpCover(book: CoverBook, lang: string): Promise<AutoPick> {
  const suggested = await pickFromSuggestion(book, lang);
  if (suggested) return KEEP.test(book.cover_url ?? "") ? { ...suggested, coverUrl: null } : suggested;
  // Nobody is watching this book's cover load: let readers' own requests go first.
  const pick = await inBackground(() => autoCover(book, lang)).catch((error: Error): AutoPick => {
    // A 404 means Open Library has nothing for it: record the check rather than retry forever.
    if (/responded 404/.test(error.message)) return { coverUrl: null, workId: null, title: null };
    throw error;
  });
  if (!pick.coverUrl && !book.cover_url) return { ...pick, coverUrl: await fallbackCover(book) };
  // Hardcover covers stay, but their titles still get the reader's-language fix.
  return KEEP.test(book.cover_url ?? "") ? { ...pick, coverUrl: null } : pick;
}

/**
 * Fix the covers of up to `limit` books on this reader's shelf that haven't been checked
 * yet. The reader's own client picks the books (so only their shelf is looked at); the pick
 * is saved with the server's key, since readers can't write the shared row. Returns how many
 * books were looked at and how many covers changed.
 */
export async function refreshShelfCovers(
  supabase: SupabaseClient,
  userId: string,
  lang: string,
  limit = 6,
  /** Stop starting new books after this long, so the request ends before its time limit. */
  budgetMs = 20_000,
): Promise<{ checked: number; updated: number; more: boolean }> {
  const started = Date.now();
  const { data } = await supabase
    .from("user_books")
    .select("book:books!inner(id, title, authors, isbn13, open_library_id, cover_url, cover_checked_at)")
    .eq("user_id", userId)
    .is("book.cover_checked_at", null)
    .order("updated_at", { ascending: false })
    .limit(limit);
  const books = (data ?? []).map((row) => row.book as unknown as CoverBook);

  // One book at a time: Open Library throttles bursts (each book is three requests), and a
  // throttled request leaves the book unchecked, so a burst left whole imports without covers.
  const results: boolean[] = [];
  let stopped = false;
  for (const book of books) {
    if (Date.now() - started > budgetMs) {
      stopped = true;
      break;
    }
    const outcome = await (async () => {
      try {
        const pick = await lookUpCover(book, lang);
        const { data: changed } = await writeCatalog<boolean>("refresh_book_cover", {
          p_book: book.id,
          p_cover_url: pick.coverUrl,
          p_open_library_id: pick.workId,
          p_title: pick.title,
        });
        return changed === true;
      } catch (error) {
        // Open Library down, slow or throttling: leave it unchecked and try again next time.
        console.warn("cover refresh failed", book.id, error);
        return /responded (429|503)/.test((error as Error).message) ? "throttled" : false;
      }
    })();
    if (outcome === "throttled") break;
    results.push(outcome);
  }
  // More to do: the batch was full, or time ran out before the end of it.
  const more = stopped || books.length === limit;
  return { checked: results.length, updated: results.filter(Boolean).length, more };
}

/** The language of whoever is asking, as Open Library writes it; English outside a request. */
export async function readerLanguage(): Promise<string> {
  try {
    return preferredLanguage((await headers()).get("accept-language"));
  } catch {
    return "eng";
  }
}

/**
 * From a page: once the response is sent, fix a few unchecked covers on the viewer's
 * shelf, so existing books repair themselves and new ones are checked soon after adding.
 */
export async function scheduleCoverRefresh(supabase: SupabaseClient, userId: string | null | undefined, limit = 30) {
  if (!userId) return;
  const lang = await readerLanguage();
  // Cookies can't be read once the response is gone, so carry the access token over.
  // Postgres checks it, so RLS keeps the shelf query to this reader's own books.
  const token = (await supabase.auth.getSession()).data.session?.access_token;
  if (!token) return;
  after(() => {
    const env = publicEnv();
    const client = createSupabaseClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
    return refreshShelfCovers(client, userId, lang, limit).then(() => undefined, () => undefined);
  });
}

export interface CoverCatchUp {
  configured: boolean;
  checked: number;
  /** Of those, the ones that got a cover. */
  found: number;
  failed: number;
  /** Suggested books (on nobody's shelf yet) whose cover was picked. */
  suggested: number;
}

/**
 * Picks the covers suggestions are waiting for, the same way a book on a shelf gets its cover,
 * and keeps them for everybody (src/lib/work-covers.ts). `works` are done first, in their order;
 * without them, whichever waited longest. Stops after `budgetMs`, or when Open Library keeps
 * failing: whatever is left stays wanted. Returns how many were picked.
 */
export async function pickWantedCovers({ works, lang, budgetMs }: { works?: string[]; lang?: string; budgetMs: number }): Promise<number> {
  const started = Date.now();
  let picked = 0;
  let failuresInARow = 0;
  for (const wanted of await wantedWorkCovers({ works, lang })) {
    if (Date.now() - started >= budgetMs || failuresInARow >= 3) break;
    try {
      const r = await inBackground(() => workForReader(wanted.workId, wanted.lang, wanted.title)).catch((error: Error) => {
        // Not there any more: nothing to pick, and nothing to try again soon.
        if (/responded 404/.test(error.message)) return null;
        throw error;
      });
      await keepWorkCover(wanted, { coverUrl: r?.coverUrl ?? null, workTitle: r?.work.title || null, localTitle: r?.localTitle ?? null });
      picked += 1;
      failuresInARow = 0;
    } catch (error) {
      failuresInARow += 1;
      console.warn("Suggested cover: lookup failed", wanted.workId, error instanceof Error ? error.message : error);
      // To the back of the line, so one work that always fails can't hold up the rest.
      await putOffWorkCover(wanted);
    }
  }
  return picked;
}

/**
 * The job the database runs every ten minutes: looks for covers of books that have none or
 * one nobody checked (the database decides which are due), then of suggested books, until
 * `budgetMs` runs out, nothing is left, or Open Library keeps failing (then the next run picks
 * up where this one stopped).
 */
export async function catchUpCovers({ budgetMs = 40_000 } = {}): Promise<CoverCatchUp> {
  const admin = createAdminClient();
  const report: CoverCatchUp = { configured: !!admin, checked: 0, found: 0, failed: 0, suggested: 0 };
  if (!admin) return report;
  const { data, error } = await admin.rpc("cover_catch_up_batch", { p_limit: 20 });
  if (error) {
    console.error("cover_catch_up_batch failed", error.message);
    return report;
  }
  const started = Date.now();
  let failuresInARow = 0;
  for (const book of (data ?? []) as CoverBook[]) {
    if (Date.now() - started >= budgetMs || failuresInARow >= 3) break;
    try {
      const pick = await lookUpCover(book, "eng");
      const { saved } = await writeCatalog<boolean>("refresh_book_cover", {
        p_book: book.id,
        p_cover_url: pick.coverUrl,
        p_open_library_id: pick.workId,
        // No reader here, so no reader's language to retitle the book in.
        p_title: null,
      });
      if (!saved) throw new Error("not saved");
      report.checked += 1;
      if (pick.coverUrl) report.found += 1;
      failuresInARow = 0;
    } catch (e) {
      report.failed += 1;
      failuresInARow += 1;
      console.warn("Cover catch-up: lookup failed", book.id, e instanceof Error ? e.message : e);
    }
  }
  const left = budgetMs - (Date.now() - started);
  if (left > 0 && failuresInARow < 3) report.suggested = await pickWantedCovers({ budgetMs: left });
  return report;
}

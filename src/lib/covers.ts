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
  pickCover,
  preferredLanguage,
  titleKey,
  type CoverOption,
} from "@/domain/covers";

const TIMEOUT_MS = 6000;
const EDITIONS_PAGE = 200;
const HEADERS = { Accept: "application/json", "User-Agent": "Aurora/0.1 (book club app)" };

async function getJson(url: string): Promise<unknown> {
  const res = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT_MS), headers: HEADERS, next: { revalidate: 86_400 } });
  if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
  return res.json();
}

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
    fields: "key,title",
    lang: isoLanguage(lang),
  });
  if (book.authors[0]) params.set("author", book.authors[0]);
  const json = (await getJson(`https://openlibrary.org/search.json?${params}`)) as { docs?: { key?: string; title?: string }[] };
  const want = titleKey(book.title);
  const doc = json.docs?.find((d) => typeof d.title === "string" && titleKey(d.title) === want);
  const key = doc?.key?.replace("/works/", "");
  return key && /^OL\d+W$/.test(key) ? key : null;
}

async function loadWork(workId: string) {
  const [work, editions] = await Promise.all([
    getJson(`https://openlibrary.org/works/${workId}.json`) as Promise<{ title?: string; covers?: unknown[] }>,
    getJson(`https://openlibrary.org/works/${workId}/editions.json?limit=${EDITIONS_PAGE}`),
  ]);
  const workCover = Array.isArray(work.covers) ? work.covers.find((c): c is number => typeof c === "number" && c > 0) ?? null : null;
  const title = typeof work.title === "string" ? work.title : "";
  const list = parseEditions(editions);
  // Classics have more editions than one page holds. When the work's own cover belongs to
  // one we didn't see, keep it in the running as an edition of the work's title.
  const total = (editions as { size?: unknown }).size;
  if (workCover && title && typeof total === "number" && total > EDITIONS_PAGE && !list.some((e) => e.coverId === workCover)) {
    list.push({ key: workId, title, coverId: workCover, languages: [], publisher: null, publishDate: null, format: null, isbn13: null });
  }
  return { title, workCover, editions: list };
}

/** The automatic cover for one book (null when nothing is safe) and its work id. */
export async function autoCover(book: CoverBook, lang: string): Promise<{ coverUrl: string | null; workId: string | null }> {
  const workId = await findWork(book, lang);
  if (!workId) return { coverUrl: null, workId: null };
  const work = await loadWork(workId);
  return { coverUrl: pickCover(work.editions, work.title || book.title, lang, work.workCover), workId };
}

/** Every edition cover a reader can pick from, best first. */
export async function listCoverOptions(book: CoverBook, lang: string): Promise<CoverOption[]> {
  const workId = await findWork(book, lang);
  if (!workId) return [];
  const work = await loadWork(workId);
  const options = coverOptions(work.editions, work.title || book.title, lang, work.workCover);
  const current = coverIdFromUrl(book.cover_url);
  return options.map((o) => ({ ...o, current: current !== null && coverIdFromUrl(o.coverUrl) === current }));
}

// Covers that came from Hardcover are its default (usually the original) cover; leave them.
const KEEP = /^https:\/\/assets\.hardcover\.app\//;

/**
 * Fix the covers of up to `limit` books on this reader's shelf that haven't been checked
 * yet. Runs as the reader (refresh_book_cover checks they read the book). Returns how many
 * books were looked at and how many covers changed.
 */
export async function refreshShelfCovers(supabase: SupabaseClient, userId: string, lang: string, limit = 6): Promise<{ checked: number; updated: number }> {
  const { data } = await supabase
    .from("user_books")
    .select("book:books!inner(id, title, authors, isbn13, open_library_id, cover_url, cover_source, cover_checked_at)")
    .eq("user_id", userId)
    .is("book.cover_checked_at", null)
    .eq("book.cover_source", "auto")
    .order("updated_at", { ascending: false })
    .limit(limit);
  const books = (data ?? []).map((row) => row.book as unknown as CoverBook);

  const results = await Promise.all(
    books.map(async (book) => {
      try {
        let pick: { coverUrl: string | null; workId: string | null } = { coverUrl: null, workId: null };
        if (!KEEP.test(book.cover_url ?? "")) {
          // A 404 means Open Library has nothing for it: record the check rather than retry forever.
          pick = await autoCover(book, lang).catch((error: Error) => {
            if (/responded 404/.test(error.message)) return { coverUrl: null, workId: null };
            throw error;
          });
        }
        const { data: changed } = await supabase.rpc("refresh_book_cover", {
          p_book: book.id,
          p_cover_url: pick.coverUrl,
          p_open_library_id: pick.workId,
        });
        return changed === true;
      } catch (error) {
        // Open Library down or slow: leave it unchecked and try again next time.
        console.warn("cover refresh failed", book.id, error);
        return false;
      }
    }),
  );
  return { checked: books.length, updated: results.filter(Boolean).length };
}

/**
 * From a page: once the response is sent, fix a few unchecked covers on the viewer's
 * shelf, so existing books repair themselves and new ones are checked soon after adding.
 */
export async function scheduleCoverRefresh(supabase: SupabaseClient, userId: string | null | undefined) {
  if (!userId) return;
  const lang = preferredLanguage((await headers()).get("accept-language"));
  // Cookies can't be read once the response is gone, so carry the access token over.
  // Postgres checks it, so RLS and the RPC's reader check still apply.
  const token = (await supabase.auth.getSession()).data.session?.access_token;
  if (!token) return;
  after(() => {
    const env = publicEnv();
    const client = createSupabaseClient(env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
    return refreshShelfCovers(client, userId, lang).then(() => undefined, () => undefined);
  });
}

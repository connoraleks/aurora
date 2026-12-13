import "server-only";

import type { Edition } from "@/domain/covers";
import { call } from "@/lib/hardcover";

/**
 * How many readers shelved each edition on Hardcover, so a book's default cover is the one
 * people know. Uses the app's own Hardcover key (HARDCOVER_API_TOKEN); without one, covers
 * are picked from Open Library alone. Hardcover allows aggregate data when it's credited,
 * so the cover chooser says "N readers on Hardcover".
 */

interface Popularity {
  readers: number;
  /** MARC/ISO 639-2 code, e.g. "eng". */
  language: string | null;
}

const QUERY = `query EditionReaders($isbns: [String!]!) {
  editions(where: {isbn_13: {_in: $isbns}}, limit: 5000) {
    isbn_13
    users_count
    language { code3 }
  }
}`;

// Hardcover may use ISO 639-2/T codes; Open Library uses MARC (639-2/B).
const MARC: Record<string, string> = { deu: "ger", fra: "fre", zho: "chi", ces: "cze", nld: "dut", ell: "gre", ron: "rum", fas: "per" };
const marc = (code: string | null | undefined) => (code ? MARC[code] ?? code : null);

const DAY_MS = 86_400_000;
const MAX_CACHE = 20_000;
const cache = new Map<string, { at: number; value: Popularity | null }>();

// Requests within a few milliseconds of each other (search enriches six books at once) go
// out as one query: Hardcover allows 10 at once and 60 a minute.
const BATCH_MS = 25;
const TIMEOUT_MS = 3000;
let pending: { isbns: Set<string>; waiters: (() => void)[] } | null = null;

const token = () => process.env.HARDCOVER_API_TOKEN?.trim() || null;

async function fetchBatch(isbns: string[]) {
  const key = token();
  if (!key || !isbns.length) return;
  const now = Date.now();
  try {
    const data = await Promise.race([
      call<{ editions: { isbn_13: string | null; users_count: number | null; language: { code3: string | null } | null }[] }>(
        key,
        QUERY,
        { isbns },
      ),
      new Promise<never>((_, reject) => setTimeout(() => reject(new Error("timeout")), TIMEOUT_MS)),
    ]);
    const found = new Map<string, Popularity>();
    for (const e of data.editions ?? []) {
      if (!e.isbn_13) continue;
      const prev = found.get(e.isbn_13);
      // Hardcover can list one ISBN twice; count everyone.
      found.set(e.isbn_13, {
        readers: (prev?.readers ?? 0) + (e.users_count ?? 0),
        language: prev?.language ?? marc(e.language?.code3),
      });
    }
    if (cache.size > MAX_CACHE) cache.clear();
    for (const isbn of isbns) cache.set(isbn, { at: now, value: found.get(isbn) ?? null });
  } catch (error) {
    // Hardcover down, slow or rate limited: pick from Open Library alone this time.
    console.warn("Hardcover edition popularity failed", (error as Error).message);
  }
}

function request(isbns: string[]): Promise<void> {
  if (!pending) {
    const batch = { isbns: new Set<string>(), waiters: [] as (() => void)[] };
    pending = batch;
    setTimeout(() => {
      pending = null;
      void fetchBatch([...batch.isbns]).finally(() => batch.waiters.forEach((w) => w()));
    }, BATCH_MS);
  }
  const batch = pending;
  isbns.forEach((i) => batch.isbns.add(i));
  return new Promise((resolve) => batch.waiters.push(resolve));
}

/**
 * Adds Hardcover reader counts to the editions (in place), and the language Hardcover knows
 * for editions Open Library left unlabelled, so a translation can't win on popularity.
 */
export async function addEditionReaders(editions: Edition[]): Promise<void> {
  if (!token()) return;
  const now = Date.now();
  const isbns = [...new Set(editions.flatMap((e) => (e.isbn13 ? [e.isbn13] : [])))];
  const missing = isbns.filter((i) => {
    const hit = cache.get(i);
    return !hit || now - hit.at > DAY_MS;
  });
  if (missing.length) await request(missing.slice(0, 1000));
  for (const e of editions) {
    const p = e.isbn13 ? cache.get(e.isbn13)?.value : null;
    if (!p) continue;
    e.readers = p.readers;
    if (!e.languages.length && p.language) e.languages = [p.language];
  }
}

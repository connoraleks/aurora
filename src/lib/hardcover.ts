import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { HARDCOVER_API, toImportArgs, type HardcoverUserBook } from "@/domain/hardcover";

// Hardcover's GraphQL API, server-side only (their rules: keys must never reach a browser).
// The reader's key is used for one import and never stored.

export class HardcoverError extends Error {}

const PAGE = 500;
const USER_AGENT = "BookWorms/1.0 (+https://bookworms.live)";

const LIBRARY_QUERY = `query Library($userId: Int!, $offset: Int!, $limit: Int!) {
  user_books(where: {user_id: {_eq: $userId}}, order_by: {id: asc}, limit: $limit, offset: $offset) {
    id
    status_id
    rating
    first_started_reading_date
    last_read_date
    edition { isbn_13 pages }
    book {
      id
      title
      pages
      image { url }
      contributions { author { name } }
      book_series { position featured series { id name slug books_count primary_books_count } }
    }
  }
}`;

export async function call<T>(token: string, query: string, variables: Record<string, unknown> = {}): Promise<T> {
  const key = token.trim().replace(/^bearer\s+/i, "");
  let response: Response;
  try {
    response = await fetch(HARDCOVER_API, {
      method: "POST",
      headers: { "content-type": "application/json", authorization: `Bearer ${key}`, "user-agent": USER_AGENT },
      body: JSON.stringify({ query, variables }),
      cache: "no-store",
      signal: AbortSignal.timeout(30_000),
    });
  } catch {
    throw new HardcoverError("Couldn't reach Hardcover. Try again in a minute.");
  }
  if (response.status === 401 || response.status === 403) {
    throw new HardcoverError("Hardcover didn't accept that key. Copy it again from hardcover.app/account/api.");
  }
  if (response.status === 429) throw new HardcoverError("Hardcover is busy (rate limit). Try again in a minute.");
  if (!response.ok) throw new HardcoverError(`Hardcover answered ${response.status}. Try again later.`);
  const body = (await response.json()) as { data?: T; errors?: { message: string }[] };
  if (body.errors?.length || !body.data) {
    const message = body.errors?.[0]?.message ?? "no data";
    if (/jwt|auth|permission|scope/i.test(message)) {
      throw new HardcoverError("Hardcover didn't accept that key. It needs permission to read your library.");
    }
    throw new HardcoverError(`Hardcover couldn't send your library (${message.slice(0, 120)}).`);
  }
  return body.data;
}

/** The key owner's whole library, paged. */
export async function fetchHardcoverLibrary(token: string): Promise<{ username: string | null; books: HardcoverUserBook[] }> {
  const me = await call<{ me: { id: number; username: string | null } | { id: number; username: string | null }[] }>(token, "query { me { id username } }");
  const user = Array.isArray(me.me) ? me.me[0] : me.me;
  if (!user?.id) throw new HardcoverError("Hardcover didn't say whose key this is.");
  const books: HardcoverUserBook[] = [];
  for (let offset = 0; offset < 20_000; offset += PAGE) {
    const page = await call<{ user_books: HardcoverUserBook[] }>(token, LIBRARY_QUERY, { userId: user.id, offset, limit: PAGE });
    books.push(...page.user_books);
    if (page.user_books.length < PAGE) break;
  }
  return { username: user.username, books };
}

export type ImportResult = { ok: true; added: number; skipped: number; failed: number; username: string | null } | { ok: false; error: string };

/** Read the key owner's Hardcover library and shelve it as the signed-in reader. */
export async function importFromHardcover(supabase: SupabaseClient, token: string): Promise<ImportResult> {
  const key = token.trim();
  if (key.length < 20 || key.length > 4000) return { ok: false, error: "Paste the whole API key from Hardcover." };

  let library: Awaited<ReturnType<typeof fetchHardcoverLibrary>>;
  try {
    library = await fetchHardcoverLibrary(key);
  } catch (error) {
    return { ok: false, error: error instanceof HardcoverError ? error.message : "Couldn't read your Hardcover library." };
  }

  const rows = library.books.map(toImportArgs);
  const usable = rows.filter((r): r is NonNullable<typeof r> => r !== null);
  let added = 0;
  let failed = 0;
  // A few at a time, so a big library finishes quickly without flooding the database.
  for (let i = 0; i < usable.length; i += 8) {
    const batch = usable.slice(i, i + 8);
    const results = await Promise.all(batch.map((args) => supabase.rpc("import_hardcover_book", args)));
    for (const r of results) {
      if (r.error) failed += 1;
      else added += 1;
    }
  }
  return { ok: true, added, skipped: rows.length - usable.length, failed, username: library.username };
}

import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { pickMatch, toImportPayload, type ImportRow, type ImportSource, type MatchKind } from "@/domain/imports";
import { searchBooks } from "@/lib/book-search";

// Matching and saving one batch of import rows. Rows with an ISBN (or a Goodreads id we
// already know) go straight in: the database matches them exactly, and the cover pass fills
// in covers afterwards. Only the rest are looked up by title and author.

const SEARCH_CONCURRENCY = 4;

export interface ChunkResult {
  added: number;
  merged: number;
  unsure: number;
  failed: number;
}

async function knownGoodreadsIds(supabase: SupabaseClient, rows: readonly ImportRow[]): Promise<Set<string>> {
  const ids = rows.flatMap((r) => (r.sourceId && !r.isbn13 ? [r.sourceId] : []));
  if (!ids.length) return new Set();
  const { data } = await supabase.from("books").select("goodreads_id").in("goodreads_id", ids);
  return new Set((data ?? []).map((b) => b.goodreads_id as string));
}

async function matchRow(row: ImportRow, known: Set<string>, lang: string) {
  if (row.isbn13 || (row.sourceId && known.has(row.sourceId))) return { kind: "isbn" as MatchKind, candidate: null };
  try {
    const query = `${row.title} ${row.authors[0] ?? ""}`.trim();
    return pickMatch(row, await searchBooks(query, 5, lang, { enrich: false }));
  } catch {
    // Search down: keep the export's own details rather than lose the row.
    return { kind: "own" as MatchKind, candidate: null };
  }
}

/** Run `fn` over `items`, `limit` at a time, keeping order. */
async function mapLimit<T, R>(items: readonly T[], limit: number, fn: (item: T) => Promise<R>): Promise<R[]> {
  const out: R[] = new Array(items.length);
  let next = 0;
  await Promise.all(
    Array.from({ length: Math.min(limit, items.length) }, async () => {
      while (next < items.length) {
        const i = next++;
        out[i] = await fn(items[i]);
      }
    }),
  );
  return out;
}

export async function importRows(
  supabase: SupabaseClient,
  importId: string,
  source: ImportSource,
  rows: readonly ImportRow[],
  lang: string,
): Promise<ChunkResult> {
  const known = source === "goodreads" ? await knownGoodreadsIds(supabase, rows) : new Set<string>();
  const matches = await mapLimit(rows, SEARCH_CONCURRENCY, (row) => matchRow(row, known, lang));
  const result: ChunkResult = { added: 0, merged: 0, unsure: 0, failed: 0 };
  // One at a time: two rows can be the same book, and the second should merge into the first.
  for (let i = 0; i < rows.length; i++) {
    const payload = toImportPayload(rows[i], matches[i], source);
    const { data, error } = await supabase.rpc("import_book", { p_import: importId, p_row: payload });
    if (error || !data) {
      result.failed += 1;
      continue;
    }
    if ((data as { result: string }).result === "merged") result.merged += 1;
    else {
      result.added += 1;
      if (payload.needs_check) result.unsure += 1;
    }
  }
  return result;
}

import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { applyOptions, MOODS, pickMatch, toImportPayload, type ImportOptions, type ImportRow, type ImportSource, type MatchKind } from "@/domain/imports";
import { ASIN } from "@/domain/audible";
import { audibleProduct } from "@/lib/audible";
import { searchBooks } from "@/lib/book-search";

const date = z.iso.date().nullable();

/** One parsed export row as it comes back from a client (the website or the iPhone app). */
export const importRowSchema = z.object({
  sourceId: z.string().regex(/^\d{1,15}$/).nullable(),
  title: z.string().trim().min(1).max(500),
  authors: z.array(z.string().trim().min(1).max(200)).max(10),
  isbn13: z.string().regex(/^\d{13}$/).nullable(),
  pageCount: z.number().int().min(1).max(50_000).nullable(),
  publishedYear: z.number().int().min(1).max(3000).nullable(),
  seriesName: z.string().trim().min(1).max(300).nullable(),
  seriesPosition: z.number().min(0).max(9999).nullable(),
  status: z.enum(["want_to_read", "reading", "finished", "did_not_finish"]),
  rating: z.number().int().min(1).max(10).nullable(),
  startedOn: date,
  finishedOn: date,
  readCount: z.number().int().min(0).max(1000).nullable(),
  format: z.enum(["physical", "ebook", "audiobook"]).nullable(),
  review: z.string().max(5000).nullable(),
  reviewHasSpoilers: z.boolean(),
  shelves: z.array(z.string().trim().min(1).max(60)).max(20),
  moods: z.array(z.enum(MOODS)).max(5).optional(),
  pace: z.enum(["slow", "medium", "fast"]).nullable().optional(),
  asin: z.string().regex(ASIN).nullable().optional(),
  audioSeconds: z.number().int().min(1).max(999_999).nullable().optional(),
  progressPercent: z.number().min(0).max(100).nullable().optional(),
}) satisfies z.ZodType<ImportRow>;

export const importSourceSchema = z.enum(["goodreads", "storygraph", "hardcover", "audible"]);

/**
 * Audible imports are saved with the database source "goodreads" plus origin "audible": every
 * streak, league and stats query already leaves the three import sources out, and a fourth
 * would have to be added to each of them. Only the imports list shows where a file came from.
 */
const dbSource = (source: ImportSource) => (source === "audible" ? "goodreads" : source);
const fromDb = (source: string, origin: string | null): ImportSource => (origin === "audible" ? "audible" : (source as ImportSource));

/** Rows per request: small enough to finish well inside a request's time limit. */
export const MAX_IMPORT_ROWS = 25;

export const importChunkSchema = z.object({
  rows: z.array(importRowSchema).max(MAX_IMPORT_ROWS),
  options: z.object({ wantToRead: z.boolean(), reviews: z.boolean() }).optional(),
});

export async function startImport(supabase: SupabaseClient, source: ImportSource, fileName: string, total: number): Promise<{ id: string } | { error: string }> {
  const { data, error } = await supabase.rpc("start_import", {
    p_source: dbSource(source),
    p_file_name: fileName.slice(0, 200),
    p_total: Math.max(0, Math.min(Math.round(total), 100_000)),
    ...(source === "audible" ? { p_origin: "audible" } : {}),
  });
  if (error || !data) {
    return { error: error?.message.includes("too many") ? "That's a lot of imports for one day. Try again tomorrow." : "Couldn't start the import. Try again." };
  }
  return { id: data as string };
}

export interface ImportRecord {
  id: string;
  source: ImportSource;
  file_name: string | null;
  added: number;
  merged: number;
  created_at: string;
  undone_at: string | null;
}

export interface CheckRow {
  id: string;
  import_original: { title?: string; authors?: string[] } | null;
  book: { id: string; title: string; authors: string[]; cover_url: string | null; published_year: number | null };
}

/** The reader's recent imports and the matches waiting for a check. */
export async function importOverview(supabase: SupabaseClient, userId: string): Promise<{ imports: ImportRecord[]; checks: CheckRow[] }> {
  const [{ data: imports }, { data: checks }] = await Promise.all([
    supabase.from("imports").select("id, source, origin, file_name, added, merged, created_at, undone_at").order("created_at", { ascending: false }).limit(10),
    supabase
      .from("user_books")
      .select("id, import_original, book:books!inner(id, title, authors, cover_url, published_year)")
      .eq("user_id", userId)
      .eq("needs_check", true)
      .order("created_at", { ascending: true })
      .limit(100),
  ]);
  const records = ((imports ?? []) as (Omit<ImportRecord, "source"> & { source: string; origin: string | null })[]).map(({ origin, ...r }) => ({
    ...r,
    source: fromDb(r.source, origin),
  }));
  return { imports: records, checks: (checks ?? []) as unknown as CheckRow[] };
}

/** "Looks right": the match stays and drops off the check list. */
export async function confirmMatch(supabase: SupabaseClient, entryId: string) {
  // Also gives the book the export's names when the catalog's are in another script or casing.
  await supabase.rpc("confirm_import_match", { p_entry: entryId });
}

const originalSchema = z.object({
  title: z.string().trim().min(1).max(500),
  authors: z.array(z.string().max(200)).max(10).default([]),
  pages: z.number().int().positive().max(50_000).nullable().default(null),
});

/** "Wrong book": move the entry to a book made from the export's own title and author. */
export async function swapToOriginal(supabase: SupabaseClient, entryId: string): Promise<boolean> {
  const { data: entry } = await supabase.from("user_books").select("id, import_original").eq("id", entryId).maybeSingle();
  const original = originalSchema.safeParse(entry?.import_original);
  if (!entry || !original.success) return false;
  // A plain book of its own (no catalog ids), so it can't latch onto the wrong match again.
  const { data: book } = await supabase
    .from("books")
    .insert({ title: original.data.title, authors: original.data.authors, page_count: original.data.pages })
    .select("id")
    .single();
  if (!book) return false;
  const { error } = await supabase
    .from("user_books")
    .update({ book_id: book.id, needs_check: false, import_original: null, cover_url: null })
    .eq("id", entryId);
  return !error;
}

// Matching and saving one batch of import rows. Rows with an ISBN (or a Goodreads or
// Hardcover id we already know) go straight in: the database matches them exactly, and the cover pass fills
// in covers afterwards. Only the rest are looked up by title and author.

const SEARCH_CONCURRENCY = 4;

export interface ChunkResult {
  added: number;
  merged: number;
  unsure: number;
  failed: number;
}

/** The rows' own book ids (Goodreads or Hardcover) that the catalog already knows. */
async function knownSourceIds(supabase: SupabaseClient, source: ImportSource, rows: readonly ImportRow[]): Promise<Set<string>> {
  if (source === "storygraph") return new Set();
  if (source === "audible") {
    const asins = rows.flatMap((r) => (r.asin ? [r.asin] : []));
    if (!asins.length) return new Set();
    const { data } = await supabase.from("books").select("audible_asin").in("audible_asin", asins);
    return new Set((data ?? []).map((b) => b.audible_asin as string));
  }
  const column = source === "goodreads" ? "goodreads_id" : "hardcover_id";
  const ids = rows.flatMap((r) => (r.sourceId && !r.isbn13 ? [r.sourceId] : []));
  if (!ids.length) return new Set();
  const { data } = await supabase.from("books").select(column).in(column, ids);
  return new Set(((data ?? []) as unknown as Record<string, string>[]).map((b) => b[column]));
}

async function matchRow(row: ImportRow, known: Set<string>, lang: string) {
  if (row.isbn13 || (row.sourceId && known.has(row.sourceId)) || (row.asin && known.has(row.asin))) return { kind: "isbn" as MatchKind, candidate: null };
  try {
    const query = `${row.title} ${row.authors[0] ?? ""}`.trim();
    return pickMatch(row, await searchBooks(query, 5, lang, { enrich: false, crossCheck: false }));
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

/** `source` comes from the import itself (set when it started), never from the batch. */
export async function importRows(
  supabase: SupabaseClient,
  importId: string,
  allRows: readonly ImportRow[],
  lang: string,
  options?: ImportOptions,
): Promise<ChunkResult> {
  const rows = options ? applyOptions(allRows, options) : allRows;
  const { data: started } = await supabase.from("imports").select("source, origin").eq("id", importId).maybeSingle();
  const source = importSourceSchema.safeParse(started ? fromDb(started.source, started.origin) : null);
  if (!source.success) return { added: 0, merged: 0, unsure: 0, failed: rows.length };
  const named = source.data === "audible" ? await mapLimit(rows, SEARCH_CONCURRENCY, nameFromAudible) : rows;
  return saveRows(supabase, importId, source.data, named, lang);
}

/**
 * Audible's files can leave a book's author out (the listening log names only the title). Its
 * public catalog (no account) fills in the author, series and length from the ASIN, so the
 * book can be matched like any other.
 */
async function nameFromAudible(row: ImportRow): Promise<ImportRow> {
  if (!row.asin || (row.authors.length && row.audioSeconds)) return row;
  const product = await audibleProduct(row.asin);
  if (!product) return row;
  return {
    ...row,
    title: row.title === row.asin || !row.title ? product.title : row.title,
    authors: row.authors.length ? row.authors : product.authors,
    seriesName: row.seriesName ?? product.seriesName,
    seriesPosition: row.seriesName ? row.seriesPosition : product.seriesPosition,
    audioSeconds: row.audioSeconds ?? product.runtimeSeconds,
  };
}

async function saveRows(supabase: SupabaseClient, importId: string, source: ImportSource, rows: readonly ImportRow[], lang: string): Promise<ChunkResult> {
  const known = await knownSourceIds(supabase, source, rows);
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

"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { z } from "zod";
import { preferredLanguage } from "@/domain/covers";
import type { ImportRow } from "@/domain/imports";
import { scheduleCoverRefresh } from "@/lib/covers";
import { importRows, type ChunkResult } from "@/lib/imports";
import { createClient, getViewer } from "@/lib/supabase/server";

const date = z.iso.date().nullable();

const rowSchema = z.object({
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
}) satisfies z.ZodType<ImportRow>;

/** Rows per request: small enough to finish well inside a request's time limit. */
const MAX_ROWS = 25;

export async function startImportAction(source: "goodreads", fileName: string, total: number): Promise<{ id: string } | { error: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("start_import", {
    p_source: source,
    p_file_name: fileName.slice(0, 200),
    p_total: Math.max(0, Math.min(total, 100_000)),
  });
  if (error || !data) {
    return { error: error?.message.includes("too many") ? "That's a lot of imports for one day. Try again tomorrow." : "Couldn't start the import. Try again." };
  }
  return { id: data as string };
}

export async function importChunkAction(importId: string, rows: unknown): Promise<ChunkResult | { error: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const id = z.uuid().safeParse(importId);
  const parsed = z.array(rowSchema).max(MAX_ROWS).safeParse(rows);
  if (!id.success || !parsed.success) return { error: "Some books didn't come through. Try again." };
  const supabase = await createClient();
  const lang = preferredLanguage((await headers()).get("accept-language"));
  const result = await importRows(supabase, id.data, "goodreads", parsed.data, lang);
  // Covers for the new books, once this response is sent.
  await scheduleCoverRefresh(supabase, viewer.id, MAX_ROWS);
  return result;
}

export async function finishImportAction(importId: string) {
  const id = z.uuid().parse(importId);
  const supabase = await createClient();
  await supabase.rpc("finish_import", { p_import: id });
  revalidatePath("/", "layout");
}

export async function undoImportAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("importId"));
  const supabase = await createClient();
  await supabase.rpc("undo_import", { p_import: id });
  revalidatePath("/", "layout");
}

/** "Looks right": the match stays and drops off the check list. */
export async function confirmMatchAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("entryId"));
  const supabase = await createClient();
  await supabase.from("user_books").update({ needs_check: false, import_original: null }).eq("id", id);
  revalidatePath("/shelf/import");
  revalidatePath("/shelf");
}

/** "Not this book": move the entry to a book made from the export's own title and author. */
export async function useOriginalAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("entryId"));
  const supabase = await createClient();
  const { data: entry } = await supabase.from("user_books").select("id, import_original").eq("id", id).maybeSingle();
  const original = z
    .object({ title: z.string().trim().min(1).max(500), authors: z.array(z.string().max(200)).max(10).default([]), pages: z.number().int().positive().max(50_000).nullable().default(null) })
    .safeParse(entry?.import_original);
  if (!entry || !original.success) return;

  // A plain book of its own (no catalog ids), so it can't latch onto the wrong match again.
  const { data: book } = await supabase
    .from("books")
    .insert({ title: original.data.title, authors: original.data.authors, page_count: original.data.pages })
    .select("id")
    .single();
  if (!book) return;
  await supabase
    .from("user_books")
    .update({ book_id: book.id, needs_check: false, import_original: null, cover_url: null })
    .eq("id", id);
  revalidatePath("/", "layout");
}

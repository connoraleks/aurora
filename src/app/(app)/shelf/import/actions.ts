"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { z } from "zod";
import { preferredLanguage } from "@/domain/covers";
import { scheduleCoverRefresh } from "@/lib/covers";
import type { ImportSource } from "@/domain/imports";
import { confirmMatch, importChunkSchema, importRows, importSourceSchema, MAX_IMPORT_ROWS, startImport, swapToOriginal, type ChunkResult } from "@/lib/imports";
import { createClient, getViewer } from "@/lib/supabase/server";

export async function startImportAction(source: ImportSource, fileName: string, total: number): Promise<{ id: string } | { error: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const checked = importSourceSchema.safeParse(source);
  if (!checked.success) return { error: "Couldn't start the import. Try again." };
  return startImport(await createClient(), checked.data, fileName, total);
}

export async function importChunkAction(importId: string, rows: unknown): Promise<ChunkResult | { error: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const id = z.uuid().safeParse(importId);
  const parsed = importChunkSchema.shape.rows.safeParse(rows);
  if (!id.success || !parsed.success) return { error: "Some books didn't come through. Try again." };
  const supabase = await createClient();
  const lang = preferredLanguage((await headers()).get("accept-language"));
  const result = await importRows(supabase, id.data, parsed.data, lang);
  // Covers for the new books, once this response is sent.
  await scheduleCoverRefresh(supabase, viewer.id, MAX_IMPORT_ROWS);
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
  await confirmMatch(await createClient(), id);
  revalidatePath("/shelf/import");
  revalidatePath("/shelf");
}

/** "Not this book": move the entry to a book made from the export's own title and author. */
export async function useOriginalAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("entryId"));
  await swapToOriginal(await createClient(), id);
  revalidatePath("/", "layout");
}

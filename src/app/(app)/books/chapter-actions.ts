"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { asinFromInput, type AudibleCandidate } from "@/domain/audible";
import { parseChapterLines } from "@/domain/chapters";
import { parseDuration } from "@/domain/progress";
import { fetchAudibleChapters, searchAudible } from "@/lib/audible";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface ChapterFormState {
  error?: string;
  ok?: string;
}

const listSchema = z.object({
  bookId: z.uuid(),
  kind: z.enum(["text", "audio"]),
  lines: z.string().max(60_000),
  totalPages: z.union([z.literal(""), z.coerce.number().int().min(1).max(50_000)]).default(""),
  audioLength: z.string().max(20).default(""),
});

/** Save a typed-in chapter list (one per line). An empty box clears it. */
export async function saveChapterListAction(_prev: ChapterFormState, formData: FormData): Promise<ChapterFormState> {
  const parsed = listSchema.safeParse({
    bookId: formData.get("bookId"),
    kind: formData.get("kind"),
    lines: formData.get("lines") ?? "",
    totalPages: formData.get("totalPages") ?? "",
    audioLength: formData.get("audioLength") ?? "",
  });
  if (!parsed.success) return { error: "Check what you entered." };
  const { bookId, kind, lines, totalPages, audioLength } = parsed.data;

  const result = parseChapterLines(kind, lines, totalPages === "" ? null : totalPages);
  if ("error" in result) return { error: result.error };
  let seconds: number | null = null;
  if (kind === "audio" && result.chapters.length) {
    seconds = parseDuration(audioLength);
    if (!seconds) return { error: "Enter the audiobook's length, like 16:10 or 16h 10m." };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc("set_book_chapters", {
    p_book: bookId,
    p_kind: kind,
    p_chapters: result.chapters,
    p_source: "manual",
    p_audio_seconds: seconds,
  });
  if (error) return { error: error.message.includes("shelf") ? "Add the book to your library first." : error.message };
  revalidatePath(`/books/${bookId}`);
  return { ok: result.chapters.length ? `Saved ${result.chapters.length} ${result.chapters.length === 1 ? "chapter" : "chapters"}.` : "Cleared." };
}

/** Audible catalog matches for a book, to pick the right edition. */
export async function searchAudibleAction(query: string): Promise<AudibleCandidate[] | { error: string }> {
  if (!(await getViewer())) return { error: "Sign in first." };
  const asin = asinFromInput(query);
  if (asin) return [{ asin, title: `ASIN ${asin}`, authors: [], narrators: [], runtimeSeconds: null }];
  return searchAudible(query);
}

/** Fetch the chapter times for an Audible edition and save them on the book. */
export async function fetchAudibleChaptersAction(bookId: string, asinInput: string): Promise<ChapterFormState> {
  const ids = z.object({ bookId: z.uuid() }).safeParse({ bookId });
  const asin = asinFromInput(asinInput);
  if (!ids.success || !asin) return { error: "That doesn't look like an Audible link or ASIN." };
  if (!(await getViewer())) return { error: "Sign in first." };

  const found = await fetchAudibleChapters(asin);
  if (!found) return { error: "Couldn't find chapter times for that edition. You can type them in instead." };

  const supabase = await createClient();
  const { error } = await supabase.rpc("set_book_chapters", {
    p_book: bookId,
    p_kind: "audio",
    p_chapters: found.chapters,
    p_source: "audnexus",
    p_audio_seconds: found.runtimeSeconds,
    p_audible_asin: asin,
  });
  if (error) return { error: error.message.includes("shelf") ? "Add the book to your library first." : "Couldn't save the chapters." };
  revalidatePath(`/books/${bookId}`);
  return { ok: `Added ${found.chapters.length} audiobook ${found.chapters.length === 1 ? "chapter" : "chapters"}.` };
}

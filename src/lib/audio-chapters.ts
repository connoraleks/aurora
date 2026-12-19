import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { pickAudibleEdition } from "@/domain/audible";
import { fetchAudibleChaptersOrThrow, searchAudibleOrThrow } from "@/lib/audible";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Audiobook chapter times without anyone asking: the full English reading of the book on
 * Audible's public catalog (pickAudibleEdition), then that edition's chapters from Audnexus,
 * saved on the book for every reader. Two ways in, like the trade links:
 *  - lookUpAudioChaptersIfDue: after someone opens the book's page (website or iPhone);
 *  - catchUpAudioChapters: every 20 minutes (woken by the database), books on anyone's shelf.
 * A book is looked up once, again after 30 days when nothing was found. When the pick is
 * wrong or missing, readers choose an edition in Log progress's Chapter tab or under Chapters.
 */

interface DueBook {
  id: string;
  title: string;
  authors: string[];
  audible_asin: string | null;
}

/** Fewer than this many entries isn't a chapter list worth having (one track for the whole book). */
const MIN_CHAPTERS = 3;

/** Looks one book up and saves what was found (or that nothing was). Throws when Audible or Audnexus can't be reached. */
async function lookUp(admin: SupabaseClient, book: DueBook): Promise<boolean> {
  let asin = book.audible_asin;
  if (!asin) {
    const query = [book.title, book.authors[0]].filter(Boolean).join(" ");
    asin = pickAudibleEdition(book, await searchAudibleOrThrow(query))?.asin ?? null;
  }
  const found = asin ? await fetchAudibleChaptersOrThrow(asin) : null;
  const chapters = found && found.chapters.length >= MIN_CHAPTERS ? found.chapters : [];
  const { data, error } = await admin.rpc("save_found_audio_chapters", {
    p_book: book.id,
    p_chapters: chapters,
    p_audio_seconds: chapters.length ? found!.runtimeSeconds : null,
    p_audible_asin: chapters.length ? asin : null,
  });
  if (error) {
    console.warn("Audio chapters: saving failed", error.message);
    return false;
  }
  return (data as number) > 0;
}

/** After a book page is sent: look this book up if it's due. Never throws. */
export async function lookUpAudioChaptersIfDue(bookId: string): Promise<void> {
  const admin = createAdminClient();
  if (!admin) return;
  const { data, error } = await admin.rpc("audio_chapters_due", { p_book: bookId });
  // Before the migration is live there is no such function: nothing to do.
  const book = !error && Array.isArray(data) ? (data[0] as DueBook | undefined) : undefined;
  if (!book) return;
  try {
    await lookUp(admin, book);
  } catch (e) {
    console.warn("Audio chapters: lookup failed", e instanceof Error ? e.message : e);
  }
}

export interface AudioChaptersCatchUp {
  configured: boolean;
  checked: number;
  found: number;
  failed: number;
}

const pause = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * The job: books on someone's shelf, one at a time with a short pause (Audible's catalog and
 * Audnexus are free services), until `budgetMs` runs out, `limit` books are done, nothing is
 * left, or they keep failing (the next run picks up where this one stopped).
 */
export async function catchUpAudioChapters({ budgetMs = 45_000, limit = 25 } = {}): Promise<AudioChaptersCatchUp> {
  const admin = createAdminClient();
  const report: AudioChaptersCatchUp = { configured: !!admin, checked: 0, found: 0, failed: 0 };
  if (!admin) return report;

  const { data, error } = await admin.rpc("audio_chapters_batch", { p_limit: limit });
  if (error) {
    console.error("audio_chapters_batch failed", error.message);
    return report;
  }
  const started = Date.now();
  let failuresInARow = 0;
  for (const book of (data ?? []) as DueBook[]) {
    if (Date.now() - started > budgetMs || failuresInARow >= 3) break;
    try {
      if (await lookUp(admin, book)) report.found += 1;
      report.checked += 1;
      failuresInARow = 0;
    } catch (e) {
      report.failed += 1;
      failuresInARow += 1;
      console.warn("Audio chapters: lookup failed", e instanceof Error ? e.message : e);
    }
    await pause(400);
  }
  return report;
}

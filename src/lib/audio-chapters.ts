import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { audibleSearches, pickAudibleEdition, pickShortReading, type AudibleCandidate } from "@/domain/audible";
import { pause } from "@/domain/wait";
import { fetchAudibleChaptersOrThrow, searchAudibleOrThrow } from "@/lib/audible";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Audiobook chapter times without anyone asking: the full English reading of the book on
 * Audible's public catalog (pickAudibleEdition), then that edition's chapters from Audnexus,
 * saved on the book for every reader. Two ways in, like the trade links:
 *  - lookUpAudio: when someone opens the page of a book that's due (website or iPhone);
 *  - catchUpAudioChapters: every 20 minutes (woken by the database), books on anyone's shelf.
 * A book is looked up once, again after 30 days when nothing was found. When the pick is
 * wrong or missing, readers choose an edition in Log progress's Chapter tab or under Chapters.
 * A recording without a chapter list (a short story, one long track) still gives its length.
 */

interface DueBook {
  id: string;
  title: string;
  authors: string[];
  audible_asin: string | null;
}

/** Fewer than this many entries isn't a chapter list worth having (one track for the whole book). */
const MIN_CHAPTERS = 3;

/** What a book's row says about whether to look its audiobook up. */
export interface AudioLookupState {
  comic_kind?: string | null;
  audio_chapters_source?: string | null;
  audio_chapters_checked_at?: string | null;
  audio_seconds: number | null;
}

const RETRY_MS = 30 * 86_400_000;
/**
 * Lookups before this turned down short recordings (until 2026-12-30), and titles and authors
 * written another way ("Dark Tower I", "Cixin Liu"), so a book without a length is asked about
 * once more.
 */
const RULES_SINCE = Date.parse("2027-01-02T06:00:00Z");

/** The same rule as app.audio_chapters_wanted in the database, plus the one more time above. */
export function audioLookupDue(book: AudioLookupState, now = Date.now()): boolean {
  if (book.audio_chapters_source || book.comic_kind) return false;
  if (!book.audio_chapters_checked_at) return true;
  const checked = Date.parse(book.audio_chapters_checked_at);
  return checked < now - RETRY_MS || (book.audio_seconds == null && checked < RULES_SINCE);
}

/** Looks one book up and saves what was found (or that nothing was). Throws when Audible or Audnexus can't be reached. */
async function lookUp(admin: SupabaseClient, book: DueBook): Promise<boolean> {
  let asin = book.audible_asin;
  let seconds: number | null = null;
  if (!asin) {
    const editions: AudibleCandidate[] = [];
    let full: AudibleCandidate | null = null;
    for (const [i, query] of audibleSearches(book).entries()) {
      if (i > 0) await pause(250);
      editions.push(...(await searchAudibleOrThrow(query)));
      full = pickAudibleEdition(book, editions);
      if (full) break;
    }
    asin = full?.asin ?? null;
    seconds = (full ?? pickShortReading({ ...book, pages: await pagesOf(admin, book.id) }, editions))?.runtimeSeconds ?? null;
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
  if (!chapters.length) return saveLength(admin, book.id, found?.runtimeSeconds ?? seconds);
  return (data as number) > 0;
}

async function pagesOf(admin: SupabaseClient, bookId: string): Promise<number | null> {
  const { data } = await admin.from("books").select("page_count").eq("id", bookId).maybeSingle<{ page_count: number | null }>();
  return data?.page_count ?? null;
}

/** The audiobook's length alone. One the book already has stays. */
async function saveLength(admin: SupabaseClient, bookId: string, seconds: number | null): Promise<boolean> {
  if (!seconds) return false;
  const { data, error } = await admin.from("books").update({ audio_seconds: seconds }).eq("id", bookId).is("audio_seconds", null).select("id");
  if (error) console.warn("Audio chapters: saving the length failed", error.message);
  return !!data?.length;
}

/** Looks up a book that's due (audioLookupDue). True when something was saved. Never throws. */
export async function lookUpAudio(book: DueBook): Promise<boolean> {
  const admin = createAdminClient();
  if (!admin) return false;
  try {
    return await lookUp(admin, book);
  } catch (e) {
    console.warn("Audio chapters: lookup failed", e instanceof Error ? e.message : e);
    return false;
  }
}

export interface AudioChaptersCatchUp {
  configured: boolean;
  checked: number;
  found: number;
  failed: number;
}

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

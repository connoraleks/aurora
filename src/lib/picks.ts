import "server-only";

import Anthropic from "@anthropic-ai/sdk";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";
import type { SupabaseClient } from "@supabase/supabase-js";
import { after } from "next/server";
import { z } from "zod";
import { dayKey, shortDay } from "@/domain/days";
import {
  keysFor,
  matchKey,
  OPEN_LIBRARY_DISCOVER_FIELDS,
  parseOpenLibraryWorks,
  type Suggestion,
} from "@/domain/discovery";
import {
  canPick,
  finalPicks,
  parseStoredPicks,
  pickMatches,
  picksBasis,
  picksPrompt,
  PICKS_SYSTEM,
  sharedShelf,
  storedPick,
  type PicksShelfEntry,
  type RawPick,
  type StoredPick,
} from "@/domain/picks";
import { inBackground, openLibraryJson } from "@/lib/open-library";
import { createAdminClient } from "@/lib/supabase/admin";

/*
 * "Picked for you": a weekly list Claude chooses from the reader's shelf, checked against
 * Open Library. It is made in the background after a Discover visit and shown next time.
 *
 * Spending guards (Connor's rule: no bug may run up the API bill):
 * - The database decides who may call: public.claim_reader_picks() allows one try per
 *   reader per day, a fresh list at most weekly (sooner after a finished book), and at most
 *   50 calls a day and 400 a month for everyone together. It runs with the secret key only.
 * - One request per claim: no retries, a capped max_tokens and a timeout.
 * - Kill switch: PICKS_ENABLED=false in Vercel stops every call. No ANTHROPIC_API_KEY, no calls.
 *
 * Each reader has their own off switch too (Settings → Privacy, `user_settings.weekly_picks`).
 * While it is off the database refuses the claim and keeps no list, so nothing here can
 * send that reader's shelf to Anthropic; the checks in this file only save the wasted work.
 */

const MODEL = "claude-opus-5-5";
const MAX_TOKENS = 5000;
const TIMEOUT_MS = 90_000;

const PicksSchema = z.object({
  picks: z.array(z.object({ title: z.string(), author: z.string(), why: z.string() })),
});

export function picksEnabled(): boolean {
  return !!process.env.ANTHROPIC_API_KEY?.trim() && process.env.PICKS_ENABLED?.trim().toLowerCase() !== "false";
}

/** Whether the reader has "Picked for you" on. It is on unless they switched it off. */
export async function weeklyPicksOn(supabase: SupabaseClient, userId: string): Promise<boolean> {
  const { data } = await supabase
    .from("user_settings")
    .select("weekly_picks")
    .eq("user_id", userId)
    .maybeSingle<{ weekly_picks: boolean }>();
  return data?.weekly_picks !== false;
}

/** The reader's current picks as a Discover row, or null when there are none yet. */
export async function loadPicks(
  supabase: SupabaseClient,
  userId: string,
): Promise<{ title: string; note: string; items: Suggestion[] } | null> {
  const { data } = await supabase
    .from("reader_picks")
    .select("picks, basis, made_at")
    .eq("user_id", userId)
    .maybeSingle<{ picks: unknown; basis: number; made_at: string | null }>();
  if (!data?.made_at) return null;
  const picks = parseStoredPicks(data.picks);
  if (picks.length === 0) return null;
  const date = shortDay(dayKey(data.made_at, "UTC"));
  return {
    title: "Picked for you",
    note: `Chosen by Claude from your ${data.basis} books · ${date}`,
    items: picks.map(toSuggestion),
  };
}

function toSuggestion(p: StoredPick): Suggestion {
  return {
    key: matchKey(p.openLibraryId, p.title, p.authors),
    bookId: null,
    candidate: {
      title: p.title,
      subtitle: null,
      authors: p.authors,
      coverUrl: p.coverUrl,
      publishedYear: p.publishedYear,
      pageCount: p.pageCount,
      isbn13: p.isbn13,
      openLibraryId: p.openLibraryId,
      googleBooksId: null,
    },
    reason: p.why,
    people: [],
    rating: p.rating,
    pages: p.pageCount,
    moods: [],
    genres: p.genres,
    social: null,
  };
}

/** Readers this server instance tried lately: skips even asking the database on every visit. */
const recentlyTried = new Map<string, number>();
const LOCAL_COOLDOWN_MS = 6 * 3600 * 1000;

/**
 * Makes the reader's picks after the response is sent, when they're due. Safe to call on
 * every Discover visit: the database claim decides whether anything is spent.
 */
export function schedulePicks(userId: string) {
  if (!picksEnabled()) return;
  const last = recentlyTried.get(userId);
  if (last && Date.now() - last < LOCAL_COOLDOWN_MS) return;
  recentlyTried.set(userId, Date.now());
  if (recentlyTried.size > 5000) recentlyTried.clear();
  try {
    after(() =>
      inBackground(() => makePicks(userId)).catch((error) => console.warn("Picks: making picks failed", error)),
    );
  } catch (error) {
    // Outside a request (tests, scripts): nothing to schedule on.
    console.warn("Picks: could not schedule", error);
  }
}

interface ShelfBookRow {
  status: string;
  rating: number | null;
  moods: string[] | null;
  updated_at: string;
  private: boolean | null;
  book: { title: string; authors: string[]; open_library_id: string | null };
}

async function makePicks(userId: string) {
  const admin = createAdminClient();
  if (!admin || !picksEnabled()) return;
  // Switched off by the reader: don't even read their shelf.
  if (!(await weeklyPicksOn(admin, userId))) return;

  const [{ data: shelfData }, { data: dismissals }, { data: taste }] = await Promise.all([
    admin
      .from("user_books")
      .select("status, rating, moods, updated_at, private, book:books!inner(title, authors, open_library_id)")
      .eq("user_id", userId)
      .order("updated_at", { ascending: false })
      .limit(300),
    admin
      .from("discovery_dismissals")
      .select("item_key, title, authors, reason, until")
      .eq("user_id", userId)
      .order("created_at", { ascending: false })
      .limit(60),
    admin
      .from("reader_tastes")
      .select("genres, avoid_genres, max_pages")
      .eq("user_id", userId)
      .maybeSingle<{ genres: string[]; avoid_genres: string[]; max_pages: number | null }>(),
  ]);
  const shelf = (shelfData ?? []) as unknown as ShelfBookRow[];
  // Books the reader keeps private are never sent anywhere: the list is written from the rest.
  const shared = sharedShelf(shelf);
  if (!canPick(shared)) return;

  // The spending guard. Nothing below runs unless the database says this call is allowed.
  const { data: allowed, error } = await admin.rpc("claim_reader_picks", { p_user: userId });
  if (error || allowed !== true) return;

  const entries: PicksShelfEntry[] = shared.map((e) => ({
    status: e.status,
    rating: e.rating,
    moods: e.moods,
    title: e.book.title,
    authors: e.book.authors,
  }));
  const dismissed = (dismissals ?? []) as {
    item_key: string;
    title: string | null;
    authors: string[];
    reason: string | null;
    until: string | null;
  }[];
  const prompt = picksPrompt({
    shelf: entries,
    turnedDown: dismissed.filter((d) => !d.until),
    taste: {
      genres: taste?.genres ?? [],
      avoidGenres: taste?.avoid_genres ?? [],
      maxPages: taste?.max_pages ?? null,
    },
  });

  const raw = await askClaude(prompt);
  if (raw.length === 0) return;

  const checked = await Promise.all(raw.map((p) => checkPick(p)));
  const known = new Set<string>(dismissed.map((d) => d.item_key));
  // Checked here, on our side, against every book they have, so a private one is never picked for them.
  for (const e of shelf) keysFor(e.book.open_library_id, e.book.title, e.book.authors).forEach((k) => known.add(k));
  const picks = finalPicks(
    checked.filter((p): p is StoredPick => !!p),
    known,
  );
  if (picks.length < 3) {
    console.warn(`Picks: only ${picks.length} of ${raw.length} picks checked out`);
    return;
  }
  const { error: saveError } = await admin
    .from("reader_picks")
    .update({ picks, basis: picksBasis(shared), made_at: new Date().toISOString() })
    .eq("user_id", userId);
  if (saveError) console.warn("Picks: saving failed", saveError);
}

/** Exactly one request: no retries, capped output, a timeout. Any failure gives no picks. */
async function askClaude(prompt: string): Promise<RawPick[]> {
  const client = new Anthropic({ maxRetries: 0, timeout: TIMEOUT_MS });
  try {
    const message = await client.messages.parse({
      model: MODEL,
      max_tokens: MAX_TOKENS,
      system: PICKS_SYSTEM,
      messages: [{ role: "user", content: prompt }],
      output_config: { effort: "low", format: zodOutputFormat(PicksSchema) },
    });
    console.info("Picks: usage", JSON.stringify(message.usage));
    if (message.stop_reason !== "end_turn") {
      console.warn(`Picks: stopped early (${message.stop_reason})`);
      return [];
    }
    return (message.parsed_output?.picks ?? []).slice(0, 20);
  } catch (error) {
    console.warn("Picks: Claude request failed", error);
    return [];
  }
}

/** Finds the pick on Open Library. Books it can't find are dropped. */
async function checkPick(pick: RawPick): Promise<StoredPick | null> {
  const clean = (s: string) => s.replace(/["\\]/g, "").slice(0, 150);
  const params = new URLSearchParams({
    q: `title:"${clean(pick.title)}" author:"${clean(pick.author)}"`,
    fields: OPEN_LIBRARY_DISCOVER_FIELDS,
    limit: "5",
    lang: "en",
  });
  try {
    const json = await openLibraryJson(`https://openlibrary.org/search.json?${params}`, {
      timeoutMs: 8000,
      revalidate: 7 * 86_400,
    });
    const work = parseOpenLibraryWorks(json).find((w) => pickMatches(pick, w));
    return work ? storedPick(pick, work) : null;
  } catch {
    return null;
  }
}

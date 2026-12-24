import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { cookies } from "next/headers";
import { cache } from "react";
import { parsePickVote, pickVoteCode, type PickVote } from "@/domain/pick-vote";
import type { SpaceBook } from "@/domain/profile-space";
import { createClient } from "@/lib/supabase/server";

/**
 * A random id kept by a browser that voted without an account, so it gets one vote and can
 * change it. Set only as someone votes, sent only to the voting pages, and stored hashed.
 */
export const PICK_VOTER_COOKIE = "pick_voter";
/** Longer than any vote stays open. */
export const PICK_VOTER_MAX_AGE_SECONDS = 30 * 24 * 60 * 60;

/** The vote behind a link, for anyone. Null when there's none, across a block and on any error. */
export const getPickVote = cache(async (rawCode: string): Promise<PickVote | null> => {
  const code = pickVoteCode(rawCode);
  if (!code) return null;
  const [supabase, jar] = await Promise.all([createClient(), cookies()]);
  const { data, error } = await supabase.rpc("pick_vote", { p_code: code, p_browser: jar.get(PICK_VOTER_COOKIE)?.value ?? null });
  return error ? null : parsePickVote(data);
});

/** The reader's latest vote. `ready` is false before the migration is live, and then nothing offers one. */
export async function loadMyPickVote(supabase: SupabaseClient): Promise<{ ready: boolean; vote: PickVote | null }> {
  try {
    const { data, error } = await supabase.rpc("my_pick_vote");
    return error ? { ready: false, vote: null } : { ready: true, vote: parsePickVote(data) };
  } catch {
    return { ready: false, vote: null };
  }
}

/** The books a reader can put up: their own, none private, the ones they want to read first. */
export async function loadPickableBooks(supabase: SupabaseClient, userId: string): Promise<SpaceBook[]> {
  const { data, error } = await supabase
    .from("user_books")
    .select("status, cover_url, book:books!inner(id, title, authors, cover_url)")
    .eq("user_id", userId)
    .eq("private", false)
    .order("updated_at", { ascending: false })
    .limit(1000);
  if (error) throw error;
  const rows = (data ?? []) as unknown as { status: string; cover_url: string | null; book: SpaceBook }[];
  // The art they chose for their own copy wins, as it does everywhere else.
  const book = (row: (typeof rows)[number]) => ({ ...row.book, cover_url: row.cover_url ?? row.book.cover_url });
  const wanted = (row: (typeof rows)[number]) => row.status === "want_to_read";
  return [...rows.filter(wanted), ...rows.filter((r) => !wanted(r))].map(book);
}

"use server";

import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { z } from "zod";
import { pickVoteCode, pickVotePath, pickVoteProblem } from "@/domain/pick-vote";
import { PICK_VOTER_COOKIE, PICK_VOTER_MAX_AGE_SECONDS } from "@/lib/pick-vote";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface CastState {
  error?: string;
}

/** Votes, or changes a vote. Without an account, the browser gets a random id to be counted once. */
export async function castPickVoteAction(_: CastState, formData: FormData): Promise<CastState> {
  const code = pickVoteCode(String(formData.get("code") ?? ""));
  const book = z.uuid().safeParse(formData.get("book"));
  if (!code || !book.success) return { error: pickVoteProblem("pick_vote_not_found") };
  const [viewer, jar, supabase] = await Promise.all([getViewer(), cookies(), createClient()]);
  let browser: string | null = null;
  if (!viewer) {
    browser = jar.get(PICK_VOTER_COOKIE)?.value ?? randomUUID();
    jar.set(PICK_VOTER_COOKIE, browser, {
      httpOnly: true,
      secure: process.env.NODE_ENV === "production",
      sameSite: "lax",
      path: "/pick",
      maxAge: PICK_VOTER_MAX_AGE_SECONDS,
    });
  }
  const { error } = await supabase.rpc("cast_pick_vote", { p_code: code, p_book: book.data, p_browser: browser });
  revalidatePath(pickVotePath(code));
  return error ? { error: pickVoteProblem(error.message) } : {};
}

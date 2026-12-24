"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { PICK_VOTE_LENGTHS, PICK_VOTE_MAX, PICK_VOTE_MIN, PICK_VOTE_PATH, pickVoteCode, pickVotePath, pickVoteProblem } from "@/domain/pick-vote";
import { createClient } from "@/lib/supabase/server";

export interface AskState {
  error?: string;
}

const Ask = z.object({
  books: z.array(z.uuid()).min(PICK_VOTE_MIN).max(PICK_VOTE_MAX),
  hours: z.coerce.number().refine((h) => PICK_VOTE_LENGTHS.some((l) => l.hours === h)),
});

/** Puts the books up for a vote. The page then shows its link. */
export async function startPickVoteAction(_: AskState, formData: FormData): Promise<AskState> {
  const ask = Ask.safeParse({ books: formData.getAll("book"), hours: formData.get("hours") });
  if (!ask.success) return { error: pickVoteProblem("pick_vote_needs_two_to_four") };
  const supabase = await createClient();
  const { error } = await supabase.rpc("start_pick_vote", { p_books: ask.data.books, p_hours: ask.data.hours });
  if (error) return { error: pickVoteProblem(error.message) };
  revalidatePath(PICK_VOTE_PATH);
  redirect(PICK_VOTE_PATH);
}

/** Ends the open vote now, or takes a vote away with its link. */
async function change(rpc: "close_pick_vote" | "delete_pick_vote", formData: FormData): Promise<void> {
  const code = pickVoteCode(String(formData.get("code") ?? ""));
  if (!code) return;
  const supabase = await createClient();
  const { error } = await supabase.rpc(rpc, { p_code: code });
  if (error) throw new Error(pickVoteProblem(error.message));
  revalidatePath(PICK_VOTE_PATH);
  revalidatePath(pickVotePath(code));
}

export async function closePickVoteAction(formData: FormData): Promise<void> {
  await change("close_pick_vote", formData);
}

export async function deletePickVoteAction(formData: FormData): Promise<void> {
  await change("delete_pick_vote", formData);
}

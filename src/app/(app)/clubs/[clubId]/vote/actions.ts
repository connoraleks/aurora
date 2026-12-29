"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { ballotError, BOOKS_CHANGED } from "@/domain/book-vote";
import { createClient } from "@/lib/supabase/server";

export interface ActivityFormState {
  error?: string;
  ok?: string;
}

/** Why a round didn't start, by the database's code. The iPhone says the same (SocialAPI.startRound). */
function startRoundError(code: string): string {
  if (code === "23505") return "Finish the open round first.";
  if (code === "42501") return "Only club admins can start a round.";
  return "Couldn't start the round. Try again.";
}

const startSchema = z.object({
  clubId: z.uuid(),
  // Left empty, the database names it by the month ("January pick").
  title: z.string().trim().max(120),
  perMember: z.coerce.number().int().min(1).max(10),
  books: z.array(z.uuid()).max(50),
});

export async function startRoundAction(_prev: ActivityFormState, formData: FormData): Promise<ActivityFormState> {
  const parsed = startSchema.safeParse({
    clubId: formData.get("clubId"),
    title: formData.get("title"),
    perMember: formData.get("perMember") ?? 2,
    books: formData.getAll("book"),
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the round details." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("start_round", {
    p_club: parsed.data.clubId,
    p_title: parsed.data.title,
    p_per_member: parsed.data.perMember,
    p_books: parsed.data.books,
  });
  if (error) {
    return { error: startRoundError(error.code) };
  }
  revalidatePath(`/clubs/${parsed.data.clubId}/vote`);
  revalidatePath(`/clubs/${parsed.data.clubId}/wishlists`);
  revalidatePath(`/clubs/${parsed.data.clubId}`);
  return {};
}

const roundRef = z.object({ clubId: z.uuid(), roundId: z.uuid() });

/** Why a round didn't move on. The iPhone says the same (SocialAPI.advanceRound). */
function advanceRoundError(message: string): string {
  if (message.includes("at least one")) return "Nominate at least one book first.";
  if (message.includes("nobody has voted")) return "Nobody has voted yet, so there's no winner to pick.";
  return "Couldn't move the round on.";
}

/** Opens voting, or closes it. `from` is the step the page showed, so a repeat tap can't skip one. */
export async function advanceRoundAction(formData: FormData): Promise<ActivityFormState> {
  const { clubId, roundId, from } = roundRef
    .extend({ from: z.enum(["nominating", "voting"]) })
    .parse({ clubId: formData.get("clubId"), roundId: formData.get("roundId"), from: formData.get("from") });
  const supabase = await createClient();
  const { error } = await supabase.rpc("advance_round", { p_round: roundId, p_from: from });
  if (error) return { error: advanceRoundError(error.message) };
  revalidatePath(`/clubs/${clubId}/vote`);
  revalidatePath(`/clubs/${clubId}`);
  return {};
}

/** From voting back to nominations: the books stay, the votes so far don't. */
export async function reopenNominationsAction(formData: FormData): Promise<ActivityFormState> {
  const { clubId, roundId } = roundRef.parse({ clubId: formData.get("clubId"), roundId: formData.get("roundId") });
  const supabase = await createClient();
  const { error } = await supabase.rpc("reopen_nominations", { p_round: roundId });
  if (error) return { error: "Couldn't go back to nominations. Try again." };
  revalidatePath(`/clubs/${clubId}/vote`);
  revalidatePath(`/clubs/${clubId}`);
  return {};
}

export async function cancelRoundAction(formData: FormData) {
  const { clubId, roundId } = roundRef.parse({ clubId: formData.get("clubId"), roundId: formData.get("roundId") });
  const supabase = await createClient();
  await supabase.from("book_rounds").delete().eq("id", roundId).eq("club_id", clubId);
  revalidatePath(`/clubs/${clubId}/vote`);
  revalidatePath(`/clubs/${clubId}`);
}

export async function withdrawNominationAction(formData: FormData) {
  const clubId = z.uuid().parse(formData.get("clubId"));
  const nominationId = z.uuid().parse(formData.get("nominationId"));
  const supabase = await createClient();
  await supabase.from("round_nominations").delete().eq("id", nominationId);
  revalidatePath(`/clubs/${clubId}/vote`);
  revalidatePath(`/clubs/${clubId}`);
}

const ballotSchema = z.object({
  clubId: z.uuid(),
  roundId: z.uuid(),
  ranking: z.array(z.uuid()).min(1, "Rank at least one book.").max(50),
});

export async function castBallotAction(_prev: ActivityFormState, formData: FormData): Promise<ActivityFormState> {
  let ranking: unknown;
  try {
    ranking = JSON.parse(String(formData.get("ranking") ?? "[]"));
  } catch {
    return { error: "Couldn't read your ranking." };
  }
  const parsed = ballotSchema.safeParse({ clubId: formData.get("clubId"), roundId: formData.get("roundId"), ranking });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check your ranking." };
  const supabase = await createClient();
  const { error } = await supabase
    .from("round_ballots")
    .upsert({ round_id: parsed.data.roundId, ranking: parsed.data.ranking }, { onConflict: "round_id,user_id" });
  if (error) {
    // The ballot stays on the page with the books as they are now.
    if (error.code === BOOKS_CHANGED) revalidatePath(`/clubs/${parsed.data.clubId}/vote`);
    return { error: ballotError(error.code) };
  }
  revalidatePath(`/clubs/${parsed.data.clubId}/vote`);
  revalidatePath(`/clubs/${parsed.data.clubId}`);
  return { ok: "Vote saved. You can change it until voting closes." };
}

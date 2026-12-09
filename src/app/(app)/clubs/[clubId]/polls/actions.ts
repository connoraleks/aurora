"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";

export interface PollFormState {
  error?: string;
}

const createSchema = z.object({
  clubId: z.uuid(),
  question: z.string().trim().min(1, "Ask a question.").max(300),
  options: z.array(z.string().trim().max(120, "Keep options under 120 characters.")).transform((o) => o.filter(Boolean)),
  allowMultiple: z.boolean(),
});

export async function createPollAction(_prev: PollFormState, formData: FormData): Promise<PollFormState> {
  const parsed = createSchema.safeParse({
    clubId: formData.get("clubId"),
    question: formData.get("question"),
    options: formData.getAll("option").map(String),
    allowMultiple: formData.get("allowMultiple") === "on",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the poll." };
  if (parsed.data.options.length < 2) return { error: "Add at least two options." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("create_poll", {
    p_club: parsed.data.clubId,
    p_question: parsed.data.question,
    p_options: parsed.data.options.slice(0, 10),
    p_allow_multiple: parsed.data.allowMultiple,
  });
  if (error) return { error: "Couldn't create the poll." };
  revalidatePath(`/clubs/${parsed.data.clubId}`);
  redirect(`/clubs/${parsed.data.clubId}/polls`);
}

const voteSchema = z.object({ clubId: z.uuid(), optionId: z.uuid(), op: z.enum(["vote", "unvote"]) });

export async function votePollAction(formData: FormData) {
  const { clubId, optionId, op } = voteSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  if (op === "vote") {
    // A single-choice poll swaps your previous vote in the database.
    await supabase.from("poll_votes").insert({ option_id: optionId });
  } else {
    const { data: claims } = await supabase.auth.getClaims();
    await supabase.from("poll_votes").delete().eq("option_id", optionId).eq("user_id", claims?.claims?.sub ?? "");
  }
  revalidatePath(`/clubs/${clubId}`);
  revalidatePath(`/clubs/${clubId}/polls`);
}

const manageSchema = z.object({ clubId: z.uuid(), pollId: z.uuid(), op: z.enum(["close", "delete"]) });

export async function managePollAction(formData: FormData) {
  const { clubId, pollId, op } = manageSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  if (op === "close") await supabase.from("polls").update({ closed_at: new Date().toISOString() }).eq("id", pollId);
  else await supabase.from("polls").delete().eq("id", pollId);
  revalidatePath(`/clubs/${clubId}`);
  revalidatePath(`/clubs/${clubId}/polls`);
}

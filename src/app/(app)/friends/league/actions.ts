"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

function refresh() {
  revalidatePath("/friends");
  revalidatePath("/friends/league");
  revalidatePath("/home");
}

/** Join or leave the weekly friend league. */
export async function setLeagueJoinedAction(formData: FormData) {
  const joined = formData.get("joined") === "true";
  const supabase = await createClient();
  await supabase.rpc("set_league_joined", { p_joined: joined });
  refresh();
  revalidatePath("/settings");
}

/** The same, for the switch in Settings. */
export async function saveLeagueJoinedAction(joined: boolean): Promise<{ error?: string }> {
  if (!(await getViewer())) return { error: "Sign in again to change this." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_league_joined", { p_joined: joined });
  if (error) return { error: "Couldn't save that. Try again." };
  refresh();
  return {};
}

export interface DuelFormState {
  error?: string;
  done?: boolean;
}

const duelSchema = z.object({
  opponentId: z.uuid("Pick a friend to challenge."),
  metric: z.enum(["pages", "days", "finish"], "Pick what the duel is about."),
  lengthDays: z.coerce.number().int().optional(),
  bookId: z.union([z.literal(""), z.uuid()]).optional(),
});

/** The database explains refusals in plain words ("you already have a duel going with them"). */
function sentence(message: string | undefined, fallback: string) {
  if (!message || message.length > 120) return fallback;
  return `${message.charAt(0).toUpperCase()}${message.slice(1)}.`;
}

export async function createDuelAction(_prev: DuelFormState, formData: FormData): Promise<DuelFormState> {
  const parsed = duelSchema.safeParse({
    opponentId: formData.get("opponentId") ?? "",
    metric: formData.get("metric") ?? "",
    lengthDays: formData.get("lengthDays") || undefined,
    bookId: formData.get("bookId") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the form and try again." };
  const { opponentId, metric, lengthDays, bookId } = parsed.data;
  if (metric === "finish" && !bookId) return { error: "Pick a book to race through." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("create_duel", {
    p_opponent: opponentId,
    p_metric: metric,
    p_length_days: metric === "finish" ? null : (lengthDays ?? 7),
    p_book: metric === "finish" ? bookId : null,
    p_tz: await getViewerTimeZone(),
  });
  if (error) return { error: error.code === "22023" ? sentence(error.message, "That duel can't be started.") : "Couldn't send the challenge. Try again." };
  refresh();
  return { done: true };
}

const respondSchema = z.object({ duelId: z.uuid(), accept: z.enum(["true", "false"]) });

export async function respondDuelAction(formData: FormData) {
  const { duelId, accept } = respondSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  await supabase.rpc("respond_duel", { p_duel: duelId, p_accept: accept === "true", p_tz: await getViewerTimeZone() });
  refresh();
}

export async function cancelDuelAction(formData: FormData) {
  const duelId = z.uuid().parse(formData.get("duelId"));
  const supabase = await createClient();
  await supabase.rpc("cancel_duel", { p_duel: duelId });
  refresh();
}

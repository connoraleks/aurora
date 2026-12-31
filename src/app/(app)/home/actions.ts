"use server";

import { revalidatePath } from "next/cache";
import { homeToStore, resolveHome } from "@/domain/home-arrangement";
import { clearMyCheers } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";

/** The ✕ by Home's cheers: puts them away on every device and marks cheer notifications read. */
export async function clearCheersAction(): Promise<boolean> {
  const viewer = await getViewer();
  if (!viewer) return false;
  const ok = await clearMyCheers();
  if (ok) revalidatePath("/", "layout");
  return ok;
}

/** Puts Home's "Invite a friend or your club" card away for good, on the iPhone too. */
export async function dismissInvitePromptAction(): Promise<boolean> {
  const viewer = await getViewer();
  if (!viewer) return false;
  const supabase = await createClient();
  const { error } = await supabase
    .from("signup_answers")
    .upsert({ user_id: viewer.id, invite_prompt_done_at: new Date().toISOString() }, { onConflict: "user_id" });
  return !error;
}

/** Puts Home's "Set your 2027 reading goal" card away for that year, on the iPhone too. */
export async function closeGoalPromptAction(year: number): Promise<boolean> {
  const viewer = await getViewer();
  if (!viewer || !Number.isInteger(year)) return false;
  const supabase = await createClient();
  const { error } = await supabase
    .from("signup_answers")
    .upsert({ user_id: viewer.id, goal_prompt_closed_for: year }, { onConflict: "user_id" });
  if (error) return false;
  // This week offers a goal again once the card is gone.
  revalidatePath("/home");
  return true;
}

/** Saves Home's cards in the reader's order, and the ones switched off; the iPhone app follows it too. */
export async function saveHomeArrangementAction(order: string[], hidden: string[]): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to save." };
  // Unknown cards are dropped and missing ones put back, whatever was sent.
  const store = homeToStore(resolveHome(order, hidden));
  const supabase = await createClient();
  const { error } = await supabase
    .from("user_settings")
    .upsert({ user_id: viewer.id, home_order: store.order, home_hidden: store.hidden }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't save your Home. Try again." };
  revalidatePath("/home");
  return {};
}

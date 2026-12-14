"use server";

import { revalidatePath } from "next/cache";
import { parseProfileBookcaseForm, type ProfileBookcase } from "@/domain/profile-bookcase";
import { createClient, getViewer } from "@/lib/supabase/server";

/**
 * Save "How others see your bookcase": the arrangement of the bookcase on your profile,
 * whether it shows when you read each book, and the groups pinned to the top.
 */
export async function saveProfileBookcaseAction(choice: ProfileBookcase): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your bookcase." };
  const parsed = parseProfileBookcaseForm({
    arrange: choice?.arrange,
    stackSeries: choice?.stackSeries,
    showDates: choice?.showDates,
    pinned: Array.isArray(choice?.pinned) ? choice.pinned : [],
  });
  if ("error" in parsed) return { error: parsed.error };

  const supabase = await createClient();
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, ...parsed }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't save that. Try again." };

  const { data: me } = await supabase.from("profiles").select("username").eq("id", viewer.id).maybeSingle();
  if (me?.username) revalidatePath(`/people/${me.username}`);
  return {};
}

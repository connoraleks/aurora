"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient, getViewer } from "@/lib/supabase/server";

export async function markAchievementsSeenAction(): Promise<void> {
  const viewer = await getViewer();
  if (!viewer) return;
  const supabase = await createClient();
  await supabase.rpc("mark_achievements_seen");
}

const pinSchema = z.object({ key: z.string().regex(/^[a-z_]{1,40}$/), pinned: z.boolean() });

/** Pin or unpin one of your earned achievements (up to three show first on your profile). */
export async function pinAchievementAction(key: string, pinned: boolean): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to pin achievements." };
  const parsed = pinSchema.safeParse({ key, pinned });
  if (!parsed.success) return { error: "That achievement doesn't exist." };

  const supabase = await createClient();
  const { data } = await supabase.from("user_settings").select("pinned_achievements").eq("user_id", viewer.id).maybeSingle();
  const current = ((data as { pinned_achievements: string[] } | null)?.pinned_achievements ?? []).filter((k) => k !== key);
  if (pinned && current.length >= 3) return { error: "You can pin three. Unpin one first." };
  const { error } = await supabase.rpc("set_pinned_achievements", { p_keys: pinned ? [...current, key] : current });
  if (error) return { error: "Couldn't pin that. Try again." };

  const { data: me } = await supabase.from("profiles").select("username").eq("id", viewer.id).maybeSingle();
  if (me?.username) {
    revalidatePath(`/people/${me.username}`);
    revalidatePath(`/people/${me.username}/trophies`);
  }
  return {};
}

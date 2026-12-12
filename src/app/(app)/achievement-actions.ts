"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { ACHIEVEMENTS } from "@/domain/achievements";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export interface Unlock {
  key: string;
  level: number;
  levelCount: number;
  yearly: boolean;
  backfilled: boolean;
  /** What it took, e.g. "Finish 10 books". */
  text: string;
}

/**
 * Award anything newly reached and return what the reader hasn't seen yet. Called by the
 * unlock toaster as the reader moves around the app.
 */
export async function syncAchievementsAction(): Promise<Unlock[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const [unseen, catalog] = await Promise.all([
    supabase.rpc("sync_achievements", { p_tz: await getViewerTimeZone() }),
    supabase.from("achievements").select("key, thresholds, yearly"),
  ]);
  if (unseen.error || !unseen.data) return [];
  const byKey = new Map(((catalog.data ?? []) as { key: string; thresholds: number[]; yearly: boolean }[]).map((a) => [a.key, a]));
  return (unseen.data as { key: string; level: number; backfilled: boolean }[]).map((u) => {
    const entry = byKey.get(u.key);
    const yearly = entry?.yearly ?? false;
    const threshold = yearly ? 1 : (entry?.thresholds[u.level - 1] ?? 1);
    return {
      key: u.key,
      level: u.level,
      levelCount: entry?.thresholds.length ?? 1,
      yearly,
      backfilled: u.backfilled,
      text: ACHIEVEMENTS[u.key]?.goal(threshold) ?? "",
    };
  });
}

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
  if (me?.username) revalidatePath(`/people/${me.username}`);
  return {};
}

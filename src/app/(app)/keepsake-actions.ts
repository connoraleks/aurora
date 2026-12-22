"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { KEEPSAKES, MAX_SPOT_LENGTH, cleanSpots, earnedKeepsakes, moveKeepsake, parseShelfLook, toggleKeepsake } from "@/domain/shelf-look";
import { createClient, getViewer } from "@/lib/supabase/server";

/**
 * Keepsakes from the bookcase itself: tap one to move it to another shelf or put it away,
 * and set one out from its stamp in your trophy case. Customize your page still has the
 * whole Bookcase look (style and every keepsake). The iPhone app does the same through
 * ProfileSpaceAPI (moveKeepsake, setKeepsake).
 */

const keepsakeSchema = z.enum(KEEPSAKES);
const sectionSchema = z.string().min(1).max(MAX_SPOT_LENGTH).nullable();

/** Your bookcase shows on your Library and your profile: both are drawn again. */
async function refreshBookcases(supabase: Awaited<ReturnType<typeof createClient>>, userId: string) {
  revalidatePath("/shelf");
  const { data: me } = await supabase.from("profiles").select("username").eq("id", userId).maybeSingle();
  if (me?.username) revalidatePath(`/people/${me.username}`);
}

/** Move one of your keepsakes to a shelf (a bookcase section key), or back to finding its own (null). */
export async function moveKeepsakeAction(keepsake: string, section: string | null): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to move keepsakes." };
  const k = keepsakeSchema.safeParse(keepsake);
  const s = sectionSchema.safeParse(section);
  if (!k.success || !s.success) return { error: "That shelf isn't one we know." };

  const supabase = await createClient();
  const { data, error: readError } = await supabase.from("user_settings").select("bookcase_keepsake_spots").eq("user_id", viewer.id).maybeSingle();
  if (readError) return { error: "Couldn't move it. Try again." };
  const spots = moveKeepsake(cleanSpots((data as { bookcase_keepsake_spots?: unknown } | null)?.bookcase_keepsake_spots), k.data, s.data);
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, bookcase_keepsake_spots: spots }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't move it. Try again." };
  await refreshBookcases(supabase, viewer.id);
  return {};
}

/** Set one of your keepsakes out on your shelf, or put it away. Only earned ones, six at most. */
export async function setKeepsakeAction(keepsake: string, on: boolean): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your keepsakes." };
  const k = keepsakeSchema.safeParse(keepsake);
  if (!k.success) return { error: "That keepsake isn't one we know." };

  const supabase = await createClient();
  const [settings, stamps] = await Promise.all([
    supabase.from("user_settings").select("bookcase_shelf, bookcase_keepsakes").eq("user_id", viewer.id).maybeSingle(),
    supabase.from("user_achievements").select("key").eq("user_id", viewer.id),
  ]);
  if (settings.error || stamps.error) return { error: "Couldn't change your keepsakes. Try again." };
  const earned = earnedKeepsakes(((stamps.data ?? []) as { key: string }[]).map((r) => r.key));
  // Ones whose stamp is gone don't show anyway; they shouldn't hold a place either.
  const out = parseShelfLook(settings.data as Record<string, unknown> | null).keepsakes.filter((x) => earned.includes(x));
  const result = toggleKeepsake(out, k.data, on, earned);
  if ("error" in result) return { error: result.error };
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, bookcase_keepsakes: result.keepsakes }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't change your keepsakes. Try again." };
  await refreshBookcases(supabase, viewer.id);
  return {};
}

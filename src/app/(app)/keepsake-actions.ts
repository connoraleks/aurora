"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { KEEPSAKES, MAX_BEFORE_LENGTH, MAX_SPOT_LENGTH, MAX_SPOT_ORDER, cleanSpots, earnedKeepsakes, moveKeepsake, SHELF_STYLES, parseShelfLook, toggleKeepsake, type KeepsakeSpot, type ShelfStyle } from "@/domain/shelf-look";
import { createClient, getViewer } from "@/lib/supabase/server";

/**
 * Your bookcase's look from the bookcase itself: drag a keepsake anywhere, pick a shelf or put it
 * away from its menu, set one out from its stamp in your trophy case, and pick the shelf style in
 * the Library's options. Bookcase look still has all of it (style, back and every keepsake). The
 * iPhone app does the same through ProfileSpaceAPI (moveKeepsake, setKeepsake, setShelfStyle).
 */

const keepsakeSchema = z.enum(KEEPSAKES);
const spotSchema = z
  .object({
    section: z.string().min(1).max(MAX_SPOT_LENGTH),
    before: z.string().min(1).max(MAX_BEFORE_LENGTH).optional(),
    order: z.number().min(-MAX_SPOT_ORDER).max(MAX_SPOT_ORDER).optional(),
  })
  .nullable();

/** Your bookcase shows on your Library and your profile: both are drawn again. */
async function refreshBookcases(supabase: Awaited<ReturnType<typeof createClient>>, userId: string) {
  revalidatePath("/shelf");
  const { data: me } = await supabase.from("profiles").select("username").eq("id", userId).maybeSingle();
  if (me?.username) revalidatePath(`/people/${me.username}`);
}

/** Stand your books on other boards, leaving the back and your keepsakes as they are. */
export async function setShelfStyleAction(shelf: ShelfStyle): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your shelves." };
  const s = z.enum(SHELF_STYLES).safeParse(shelf);
  if (!s.success) return { error: "Choose a shelf style." };

  const supabase = await createClient();
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, bookcase_shelf: s.data }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't change your shelves. Try again." };
  await refreshBookcases(supabase, viewer.id);
  return {};
}

/** Move one of your keepsakes to a spot on a shelf, or back to finding its own (null). */
export async function moveKeepsakeAction(keepsake: string, spot: KeepsakeSpot | null): Promise<{ error?: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to move keepsakes." };
  const k = keepsakeSchema.safeParse(keepsake);
  const s = spotSchema.safeParse(spot);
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

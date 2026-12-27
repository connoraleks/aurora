"use server";

import { revalidatePath } from "next/cache";
import { setFavoriteAuthor } from "@/lib/authors";
import { createClient, getViewer } from "@/lib/supabase/server";

/** The heart on an author's page: on or off the favorites on your profile. */
export async function favoriteAuthorAction(name: string, favorite: boolean): Promise<{ favorite: boolean } | { error: string }> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in first." };
  if (typeof name !== "string" || typeof favorite !== "boolean") return { error: "Couldn't save that. Try again." };
  const result = await setFavoriteAuthor(await createClient(), viewer.id, name.trim().slice(0, 200), favorite);
  if (!("error" in result)) revalidatePath("/people/[username]", "page");
  return result;
}

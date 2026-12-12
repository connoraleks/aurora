"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { toImportArgs } from "@/domain/hardcover";
import { parseGenres, type UserSettings } from "@/domain/settings";
import { settingsSchema } from "@/domain/settings-schema";
import { displayNameSchema, usernameSchema } from "@/domain/usernames";
import { publicEnv } from "@/lib/env";
import { fetchHardcoverLibrary, HardcoverError } from "@/lib/hardcover";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface FormState {
  ok?: boolean;
  error?: string;
  fieldErrors?: Record<string, string | undefined>;
}

// ---------------------------------------------------------------------------
// Profile
// ---------------------------------------------------------------------------

const profileSchema = z.object({
  display_name: displayNameSchema,
  username: usernameSchema,
  bio: z.string().trim().max(500, "Keep your bio under 500 characters."),
  favorite_genres: z.string().max(2000),
});

export async function saveProfileAction(_prev: FormState, form: FormData): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) redirect("/sign-in");

  const parsed = profileSchema.safeParse({
    display_name: form.get("display_name") ?? "",
    username: form.get("username") ?? "",
    bio: form.get("bio") ?? "",
    favorite_genres: form.get("favorite_genres") ?? "",
  });
  if (!parsed.success) {
    const flat = z.flattenError(parsed.error).fieldErrors;
    return { fieldErrors: Object.fromEntries(Object.entries(flat).map(([k, v]) => [k, v?.[0]])) };
  }

  const supabase = await createClient();
  const { data: before } = await supabase.from("profiles").select("username").eq("id", viewer.id).single();
  const { error } = await supabase
    .from("profiles")
    .update({
      display_name: parsed.data.display_name,
      username: parsed.data.username,
      bio: parsed.data.bio || null,
      favorite_genres: parseGenres(parsed.data.favorite_genres),
    })
    .eq("id", viewer.id);
  if (error?.code === "23505") return { fieldErrors: { username: "That username is taken." } };
  if (error) return { error: "Couldn't save your profile. Try again." };

  revalidatePath("/", "layout");
  if (before?.username) revalidatePath(`/people/${before.username}`);
  return { ok: true };
}

/**
 * Point the profile at a photo the browser just uploaded to avatars/<user id>/, or clear it
 * (empty url). Older photos in the folder are removed so only the current one is kept.
 */
export async function saveAvatarAction(url: string): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };

  const prefix = `${publicEnv().NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/avatars/${viewer.id}/`;
  if (url && !url.startsWith(prefix)) return { error: "That photo didn't upload properly. Try again." };

  const supabase = await createClient();
  const { error } = await supabase.from("profiles").update({ avatar_url: url || null }).eq("id", viewer.id);
  if (error) return { error: "Couldn't save your photo. Try again." };

  const keep = url ? url.slice(prefix.length) : null;
  const { data: files } = await supabase.storage.from("avatars").list(viewer.id);
  const stale = (files ?? []).filter((f) => f.name !== keep).map((f) => `${viewer.id}/${f.name}`);
  if (stale.length) await supabase.storage.from("avatars").remove(stale);

  revalidatePath("/", "layout");
  return { ok: true };
}

// ---------------------------------------------------------------------------
// Preferences (auto-saved as you change them)
// ---------------------------------------------------------------------------

/** Save any subset of the settings. Missing row → created with defaults for the rest. */
export async function saveSettingsAction(changes: Partial<UserSettings>): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const parsed = settingsSchema.partial().safeParse(changes);
  if (!parsed.success || Object.keys(parsed.data).length === 0) return { error: "That setting isn't valid." };

  const supabase = await createClient();
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, ...parsed.data }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't save that. Try again." };

  revalidatePath("/", "layout");
  return { ok: true };
}

export async function saveProfanityFilterAction(on: boolean): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const supabase = await createClient();
  const { error } = await supabase.from("profiles").update({ filter_profanity: on }).eq("id", viewer.id);
  if (error) return { error: "Couldn't save that. Try again." };
  revalidatePath("/", "layout");
  return { ok: true };
}

// ---------------------------------------------------------------------------
// Account deletion
// ---------------------------------------------------------------------------

export async function deleteAccountAction(_prev: FormState, form: FormData): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) redirect("/sign-in");

  const supabase = await createClient();
  const { data: me } = await supabase.from("profiles").select("username").eq("id", viewer.id).single();
  const typed = String(form.get("confirm") ?? "").trim().replace(/^@/, "").toLowerCase();
  if (!me || typed !== me.username) {
    return { fieldErrors: { confirm: "Type your username exactly to confirm." } };
  }

  // Photos first: storage objects can't be removed from SQL.
  const { data: files } = await supabase.storage.from("avatars").list(viewer.id);
  if (files?.length) await supabase.storage.from("avatars").remove(files.map((f) => `${viewer.id}/${f.name}`));

  const { error } = await supabase.rpc("delete_my_account");
  if (error) return { error: "Couldn't delete your account. Try again, or contact the club organiser." };

  await supabase.auth.signOut({ scope: "local" });
  redirect("/?account=deleted");
}

// ---------------------------------------------------------------------------
// Import from Hardcover (the key is used once and never stored)
// ---------------------------------------------------------------------------

export type ImportResult = { ok: true; added: number; skipped: number; failed: number; username: string | null } | { ok: false; error: string };

export async function importHardcoverAction(token: string): Promise<ImportResult> {
  const viewer = await getViewer();
  if (!viewer) return { ok: false, error: "Sign in again." };
  const key = token.trim();
  if (key.length < 20 || key.length > 4000) return { ok: false, error: "Paste the whole API key from Hardcover." };

  let library: Awaited<ReturnType<typeof fetchHardcoverLibrary>>;
  try {
    library = await fetchHardcoverLibrary(key);
  } catch (error) {
    return { ok: false, error: error instanceof HardcoverError ? error.message : "Couldn't read your Hardcover library." };
  }

  const supabase = await createClient();
  const rows = library.books.map(toImportArgs);
  const usable = rows.filter((r): r is NonNullable<typeof r> => r !== null);
  let added = 0;
  let failed = 0;
  // A few at a time, so a big library finishes quickly without flooding the database.
  for (let i = 0; i < usable.length; i += 8) {
    const batch = usable.slice(i, i + 8);
    const results = await Promise.all(batch.map((args) => supabase.rpc("import_hardcover_book", args)));
    for (const r of results) {
      if (r.error) failed += 1;
      else added += 1;
    }
  }
  revalidatePath("/", "layout");
  return { ok: true, added, skipped: rows.length - usable.length, failed, username: library.username };
}

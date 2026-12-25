"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { describeBrowser, feedbackSchema } from "@/domain/feedback";
import { FINISH_MOMENTS, type FinishMoment } from "@/domain/finish-moment";
import { PICTURE_COLORS, PROFILE_PICTURES } from "@/domain/profile-picture";
import { parseGenres, type UserSettings } from "@/domain/settings";
import { settingsSchema } from "@/domain/settings-schema";
import { displayNameSchema, usernameSchema } from "@/domain/usernames";
import { chooseBookplatePicture, chooseReadyPicture, setPicture } from "@/lib/profile-picture";
import { loadCardBookplate } from "@/lib/share-cards";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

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

/** What saving your picture gives back: its address (null for none), or why it wasn't saved. */
export type PictureResult = { url: string | null; error?: undefined } | { error: string };

/** Point the profile at a photo the browser just uploaded to avatars/<user id>/, or clear it (empty url). */
export async function saveAvatarAction(url: string): Promise<PictureResult> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  if (!(await setPicture(await createClient(), viewer.id, url || null))) return { error: "Couldn't save your picture. Try again." };
  revalidatePath("/", "layout");
  return { url: url || null };
}

const pictureSchema = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("ready"), picture: z.enum(PROFILE_PICTURES), color: z.enum(PICTURE_COLORS) }),
  z.object({ kind: z.literal("bookplate") }),
]);

/** Make a ready-made drawing, or your own bookplate, your picture. */
export async function savePictureAction(input: z.input<typeof pictureSchema>): Promise<PictureResult> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const parsed = pictureSchema.safeParse(input);
  if (!parsed.success) return { error: "Pick a picture." };
  const supabase = await createClient();
  let url: string | null;
  if (parsed.data.kind === "ready") {
    url = await chooseReadyPicture(supabase, viewer.id, parsed.data);
  } else {
    const plate = await loadCardBookplate(supabase, viewer.id);
    if (!plate) return { error: "You don't have a bookplate yet. Make one in Customize your page." };
    url = await chooseBookplatePicture(supabase, viewer.id, plate);
  }
  if (!url) return { error: "Couldn't save your picture. Try again." };
  revalidatePath("/", "layout");
  return { url };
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

/** What happens when you finish a book (Settings → Appearance). Saved on its own, so the other settings never wait on it. */
export async function saveFinishMomentAction(value: string): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  if (!FINISH_MOMENTS.includes(value as FinishMoment)) return { error: "That setting isn't valid." };
  const supabase = await createClient();
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, finish_moment: value }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't save that. Try again." };
  revalidatePath("/", "layout");
  return { ok: true };
}

/** Whether anyone can open your page (the library card, and Settings → Privacy). Saved on its own, like the finish moment. */
export async function savePublicPageAction(on: boolean): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again." };
  const supabase = await createClient();
  const { error } = await supabase.from("user_settings").upsert({ user_id: viewer.id, public_page: on === true }, { onConflict: "user_id" });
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
  for (const bucket of ["avatars", "covers"]) {
    const { data: files } = await supabase.storage.from(bucket).list(viewer.id);
    if (files?.length) await supabase.storage.from(bucket).remove(files.map((f) => `${viewer.id}/${f.name}`));
  }

  const { error } = await supabase.rpc("delete_my_account");
  if (error) return { error: "Couldn't delete your account. Try again, or contact the club organizer." };

  await supabase.auth.signOut({ scope: "local" });
  redirect("/?account=deleted");
}

// ---------------------------------------------------------------------------
// Feedback
// ---------------------------------------------------------------------------

/** "Send feedback": a note to the people who run Book Worms (operator inbox at /reports). */
export async function sendFeedbackAction(_prev: FormState, form: FormData): Promise<FormState> {
  const viewer = await getViewer();
  if (!viewer) redirect("/sign-in");
  const parsed = feedbackSchema.safeParse({ body: form.get("body") ?? "", screen: form.get("screen") || undefined });
  if (!parsed.success) return { error: z.flattenError(parsed.error).fieldErrors.body?.[0] ?? "Check your note." };

  const supabase = await createClient();
  const { error } = await supabase.from("feedback").insert({
    body: parsed.data.body,
    platform: "web",
    screen: parsed.data.screen ?? null,
    device: describeBrowser((await headers()).get("user-agent")),
  });
  if (error) return { error: "Couldn't send that. Try again, or email us." };
  await trackUsage("Feedback.sent");
  return { ok: true };
}

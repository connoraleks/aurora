"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { GUESTBOOK_MAX, guestbookError } from "@/domain/profile-space";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface GuestbookState {
  error?: string;
  /** Changes on every post, so the form can clear itself. */
  posted?: number;
}

const signSchema = z.object({
  profileId: z.uuid(),
  body: z
    .string()
    .trim()
    .min(1, "Write a note first.")
    .max(GUESTBOOK_MAX, `Notes can be ${GUESTBOOK_MAX} characters at most.`),
});

/** Leave a note on a friend's page. The database checks you're friends and not blocked. */
export async function signGuestbookAction(_prev: GuestbookState, form: FormData): Promise<GuestbookState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in first." };
  const parsed = signSchema.safeParse({ profileId: form.get("profileId"), body: form.get("body") ?? "" });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Write a note first." };
  const supabase = await createClient();
  const { error } = await supabase.from("guestbook_entries").insert({ profile_id: parsed.data.profileId, body: parsed.data.body });
  if (error) return { error: guestbookError(error.message) };
  revalidatePath("/people/[username]", "page");
  return { posted: Date.now() };
}

/** Take down a note: your own, or any note on your page. RLS refuses the rest. */
export async function deleteGuestbookNoteAction(noteId: string): Promise<{ error?: string }> {
  const id = z.uuid().safeParse(noteId);
  if (!id.success) return { error: "Unknown note." };
  const supabase = await createClient();
  const { error } = await supabase.from("guestbook_entries").delete().eq("id", id.data);
  if (error) return { error: "Couldn't remove that note. Try again." };
  revalidatePath("/people/[username]", "page");
  return {};
}

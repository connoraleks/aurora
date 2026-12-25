"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { starterPicture } from "@/domain/profile-picture";
import { parseHeardFrom } from "@/domain/signup-answers";
import { displayNameSchema, usernameSchema } from "@/domain/usernames";
import { chooseReadyPicture } from "@/lib/profile-picture";
import { safeNextPath } from "@/lib/safe-next";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

export interface WelcomeState {
  error?: string;
  fieldErrors?: { username?: string; display_name?: string };
}

const schema = z.object({ username: usernameSchema, display_name: displayNameSchema });

export async function completeProfileAction(_prev: WelcomeState, formData: FormData): Promise<WelcomeState> {
  const viewer = await getViewer();
  if (!viewer) redirect("/sign-in");

  const parsed = schema.safeParse({ username: formData.get("username"), display_name: formData.get("display_name") });
  if (!parsed.success) {
    const flat = z.flattenError(parsed.error).fieldErrors;
    return { fieldErrors: { username: flat.username?.[0], display_name: flat.display_name?.[0] } };
  }

  const supabase = await createClient();
  const { data: saved, error } = await supabase
    .from("profiles")
    .update({ ...parsed.data, onboarded_at: new Date().toISOString() })
    .eq("id", viewer.id)
    .select("avatar_url")
    .maybeSingle();
  if (error?.code === "23505") return { fieldErrors: { username: "That username is taken." } };
  if (error) return { error: "Couldn't save your profile. Try again." };

  // Whoever didn't pick a picture keeps the drawing the page showed them. A picture that won't
  // save never holds anyone up: they have their initials, and Settings to choose from.
  if (saved && !saved.avatar_url) {
    try {
      await chooseReadyPicture(supabase, viewer.id, starterPicture(viewer.id));
    } catch (e) {
      console.error("starter picture", e);
    }
  }

  // "How did you hear about Book Worms?" is optional: a skipped or failed answer never holds
  // anyone up.
  const heardFrom = parseHeardFrom(formData.get("heard_from"));
  if (heardFrom) {
    await supabase
      .from("signup_answers")
      .upsert({ user_id: viewer.id, heard_from: heardFrom, answered_at: new Date().toISOString() }, { onConflict: "user_id" });
  }

  // The browser still remembers "/home sends you to /welcome" from a moment ago. Without
  // clearing that, it bounced between the two pages until a reload.
  revalidatePath("/", "layout");
  await trackUsage("Onboarding.finished");
  redirect(safeNextPath(String(formData.get("next") ?? "")));
}

"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { CLUB_SHARE, clubShareProblem } from "@/domain/club-showing";
import { createClient } from "@/lib/supabase/server";

/** Your link to share a club's vote or Up next: the last one you made, or a new one. The database checks who may. */
export async function shareClubLinkAction(clubId: string): Promise<{ code?: string; error?: string }> {
  if (!z.uuid().safeParse(clubId).success) return { error: CLUB_SHARE.problem };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("share_club_link", { p_club: clubId });
  if (error || typeof data !== "string") return { error: clubShareProblem(error?.message) };
  // Admins see it with the club's other links.
  revalidatePath(`/clubs/${clubId}/people`);
  return { code: data };
}

import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { parseClubShowing, type ClubShowing } from "@/domain/club-showing";
import { createClient } from "@/lib/supabase/server";

/** What a club of yours is choosing or has up next, and whether you may share it. Null when it can't be read. */
export async function loadClubShowing(supabase: SupabaseClient, clubId: string): Promise<ClubShowing | null> {
  const { data, error } = await supabase.rpc("club_showing", { p_club: clubId });
  return error ? null : parseClubShowing(data);
}

export async function getClubShowing(clubId: string): Promise<ClubShowing | null> {
  return loadClubShowing(await createClient(), clubId);
}

/** Whether every member may share it (Club settings). */
export async function getMembersShare(clubId: string): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.from("clubs").select("members_share").eq("id", clubId).maybeSingle<{ members_share: boolean }>();
  return data?.members_share ?? false;
}

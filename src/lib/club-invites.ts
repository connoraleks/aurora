import "server-only";

import type { ClubInviteOption, MyClubInvite, PendingClubInvite } from "@/domain/club-invites";
import { createClient, getViewer } from "@/lib/supabase/server";

/** Invites to clubs waiting for your answer (with enough about each club to decide). */
export async function getMyClubInvites(): Promise<MyClubInvite[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_club_invites");
  if (error) return [];
  return (data ?? []) as MyClubInvite[];
}

/**
 * Who an admin can invite: friends when the query is empty, otherwise people matching it.
 * Empty for non-admins.
 */
export async function getClubInviteOptions(clubId: string, query = ""): Promise<ClubInviteOption[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("club_invite_options", { p_club: clubId, p_query: query || null });
  if (error) return [];
  return (data ?? []) as ClubInviteOption[];
}

/** Invites an admin's club has sent that haven't been answered. */
export async function getClubPendingInvites(clubId: string): Promise<PendingClubInvite[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("club_pending_invites", { p_club: clubId });
  if (error) return [];
  return (data ?? []) as PendingClubInvite[];
}

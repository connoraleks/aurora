import "server-only";
import { cache } from "react";
import { createClient } from "@/lib/supabase/server";

/** `emblem` and `motto` are the club's look (absent before those columns are live). */
export type InvitePreview = { club_id: string; club_name: string; member_count: number; role: string; emblem?: unknown; motto?: unknown };

/**
 * The club behind an invite code, or undefined when the code is wrong, expired, revoked or
 * used up. Works signed out: only someone holding the code sees it, as when opening the link.
 * Cached per request: the invite page's metadata and body both ask.
 */
export const previewInvite = cache(async (code: string): Promise<InvitePreview | undefined> => {
  if (!code) return undefined;
  const supabase = await createClient();
  const { data } = await supabase.rpc("preview_club_invite", { p_code: code });
  return (data as InvitePreview[] | null)?.[0];
});

/** Whether the signed-in person is already in the club (members see the member list). */
export async function isClubMember(clubId: string, userId: string): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("club_memberships")
    .select("club_id")
    .eq("club_id", clubId)
    .eq("user_id", userId)
    .maybeSingle();
  return Boolean(data);
}

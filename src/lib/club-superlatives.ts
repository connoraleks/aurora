import "server-only";
import { NO_SUPERLATIVES, parseClubSuperlatives, type ClubSuperlatives } from "@/domain/club-superlatives";
import { createClient } from "@/lib/supabase/server";

/**
 * A club's superlatives as the signed-in member may see them. Asked on its own so the club's
 * page never fails over them: before the function is live, or on any error, the club simply
 * has none.
 */
export async function getClubSuperlatives(clubId: string): Promise<ClubSuperlatives> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("club_superlatives", { p_club: clubId });
    if (error) return NO_SUPERLATIVES;
    return parseClubSuperlatives(data);
  } catch {
    return NO_SUPERLATIVES;
  }
}

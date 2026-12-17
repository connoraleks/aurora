import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { NO_CLUB_LOOK, parseClubLook, type ClubLook } from "@/domain/club-look";

/**
 * A club's emblem and motto, read as the signed-in member (RLS: members only). Asked apart
 * from the club's own row so a page never fails over its look: before the club look columns
 * are live, or on any error, the club simply has none.
 */
export async function loadClubLook(supabase: SupabaseClient, clubId: string): Promise<ClubLook> {
  try {
    const { data, error } = await supabase.from("clubs").select("emblem, motto").eq("id", clubId).maybeSingle();
    if (error || !data) return NO_CLUB_LOOK;
    return parseClubLook(data as { emblem?: unknown; motto?: unknown });
  } catch {
    return NO_CLUB_LOOK;
  }
}

/** The looks of every club the reader is in, keyed by club id (clubs without one are left out). */
export async function loadClubLooks(supabase: SupabaseClient): Promise<Map<string, ClubLook>> {
  try {
    // RLS returns only the reader's own clubs.
    const { data, error } = await supabase.from("clubs").select("id, emblem, motto").or("emblem.not.is.null,motto.not.is.null");
    if (error || !data) return new Map();
    return new Map((data as { id: string; emblem?: unknown; motto?: unknown }[]).map((row) => [row.id, parseClubLook(row)]));
  } catch {
    return new Map();
  }
}

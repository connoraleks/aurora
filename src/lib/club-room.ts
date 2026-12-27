import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DEFAULT_ROOM_LOOK, parseClubRoom, parseRoomLook, type ClubRoom, type RoomLook } from "@/domain/club-room";
import { CLUB_ROOM_COLUMNS } from "@/lib/reads";
import { createClient } from "@/lib/supabase/server";

/**
 * What the club has read, as the signed-in member may see it. Asked on its own so the club's
 * page never fails over it: on any error the room simply has no numbers and no books in common.
 */
export async function loadClubRoom(supabase: SupabaseClient, clubId: string, timeZone: string): Promise<ClubRoom | null> {
  const { data, error } = await supabase.rpc("club_room", { p_club: clubId, p_tz: timeZone });
  return error ? null : parseClubRoom(data);
}

export async function getClubRoom(clubId: string, timeZone: string): Promise<ClubRoom | null> {
  return loadClubRoom(await createClient(), clubId, timeZone);
}

/** The room's shelf and keepsakes. */
export async function getRoomLook(clubId: string): Promise<RoomLook> {
  const supabase = await createClient();
  const { data, error } = await supabase.from("clubs").select(CLUB_ROOM_COLUMNS).eq("id", clubId).maybeSingle();
  return error || !data ? DEFAULT_ROOM_LOOK : parseRoomLook(data as { room_shelf?: unknown; room_keepsakes?: unknown });
}

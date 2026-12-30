"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { bookplateProblem, parseBookplate } from "@/domain/bookplate";
import { ROOM_WORDS, roomLookToStore, type RoomLook } from "@/domain/club-room";
import { clubLookToStore } from "@/domain/club-look";
import { MEMBERS_SHARE } from "@/domain/club-showing";
import { normalizeHex } from "@/domain/profile-space";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface ClubSettingsState {
  error?: string;
  ok?: string;
  fieldErrors?: Record<string, string>;
}

const detailsSchema = z.object({
  clubId: z.uuid(),
  name: z.string().trim().min(1, "Give your club a name.").max(80, "Keep it under 80 characters."),
  description: z.string().trim().max(1000, "Keep it under 1,000 characters."),
});

/** Rename the club or change its description (owner and admins; RLS checks). */
export async function saveClubDetailsAction(_prev: ClubSettingsState, formData: FormData): Promise<ClubSettingsState> {
  const parsed = detailsSchema.safeParse({
    clubId: formData.get("clubId"),
    name: formData.get("name"),
    description: formData.get("description") ?? "",
  });
  if (!parsed.success) {
    return { fieldErrors: Object.fromEntries(parsed.error.issues.map((i) => [String(i.path[0]), i.message])) };
  }
  const { clubId, name, description } = parsed.data;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("clubs")
    .update({ name, description: description || null })
    .eq("id", clubId)
    .select("id");
  if (error || !data?.length) return { error: "Couldn't save. Only the owner and admins can change the club." };
  revalidatePath(`/clubs/${clubId}`, "layout");
  return { ok: "Saved." };
}

/**
 * Save the club's color, emblem and motto (owner and admins; RLS checks, and the database checks
 * the color, the emblem's parts and the motto's length again). A null color matches the emblem.
 */
export async function saveClubLookAction(clubId: string, { color, emblem, motto }: { color: string | null; emblem: unknown; motto: string }): Promise<ClubSettingsState> {
  if (!z.uuid().safeParse(clubId).success || typeof motto !== "string") return { error: "Couldn't save the club's look." };
  if (color != null && !normalizeHex(color)) return { error: "Pick a color for the club." };
  const plate = emblem == null ? null : parseBookplate(emblem);
  if (emblem != null && !plate) return { error: "Pick a drawing or type the club's initials." };
  const problem = bookplateProblem(plate);
  if (problem) return { error: problem };
  const look = clubLookToStore({ emblem: plate, motto, color });
  const supabase = await createClient();
  const { data, error } = await supabase.from("clubs").update(look).eq("id", clubId).select("id");
  if (error || !data?.length) return { error: "Couldn't save. Only the owner and admins can change the club's look." };
  revalidatePath(`/clubs/${clubId}`, "layout");
  revalidatePath("/clubs");
  return { ok: "Saved." };
}

/**
 * Save how the club's room is decorated: its shelf and the keepsakes on it (owner and admins; RLS
 * checks, and the database checks that whoever puts a keepsake out has earned it).
 */
export async function saveClubRoomAction(clubId: string, room: RoomLook): Promise<ClubSettingsState> {
  if (!z.uuid().safeParse(clubId).success) return { error: ROOM_WORDS.notSaved };
  const supabase = await createClient();
  const { data, error } = await supabase.from("clubs").update(roomLookToStore(room)).eq("id", clubId).select("id");
  if (error?.message.includes("keepsake")) return { error: ROOM_WORDS.notEarned };
  if (error || !data?.length) return { error: ROOM_WORDS.notSaved };
  revalidatePath(`/clubs/${clubId}`, "layout");
  return { ok: "Saved." };
}

/**
 * Switch the club's superlatives on or off (owner and admins; RLS checks). Members see the
 * titles on the club's page while they're on.
 */
export async function saveClubSuperlativesAction(clubId: string, on: boolean): Promise<ClubSettingsState> {
  if (!z.uuid().safeParse(clubId).success || typeof on !== "boolean") return { error: "Couldn't save." };
  const supabase = await createClient();
  const { data, error } = await supabase.from("clubs").update({ superlatives: on }).eq("id", clubId).select("id");
  if (error || !data?.length) return { error: "Couldn't save. Only the owner and admins can switch superlatives on or off." };
  revalidatePath(`/clubs/${clubId}`, "layout");
  return { ok: on ? "Superlatives are on." : "Superlatives are off." };
}

/** Switch the club's chat on or off (admins; RLS on clubs decides). */
export async function saveClubChatAction(clubId: string, on: boolean): Promise<ClubSettingsState> {
  if (!z.uuid().safeParse(clubId).success || typeof on !== "boolean") return { error: "Couldn't save." };
  const supabase = await createClient();
  const { data, error } = await supabase.from("clubs").update({ chat_on: on }).eq("id", clubId).select("id");
  if (error || !data?.length) return { error: "Couldn't save. Only the owner and admins can switch the chat on or off." };
  revalidatePath(`/clubs/${clubId}`, "layout");
  return { ok: on ? "The chat is on." : "The chat is off." };
}

/** Let every member share the vote and Up next, or only admins (admins; RLS on clubs decides). */
export async function saveMembersShareAction(clubId: string, on: boolean): Promise<ClubSettingsState> {
  if (!z.uuid().safeParse(clubId).success || typeof on !== "boolean") return { error: MEMBERS_SHARE.problem };
  const supabase = await createClient();
  const { data, error } = await supabase.from("clubs").update({ members_share: on }).eq("id", clubId).select("id");
  if (error || !data?.length) return { error: MEMBERS_SHARE.problem };
  revalidatePath(`/clubs/${clubId}`, "layout");
  return { ok: on ? MEMBERS_SHARE.on : MEMBERS_SHARE.off };
}

const memberSchema = z.object({ clubId: z.uuid(), userId: z.uuid() });

/** Make a member an admin, or an admin a member again (owner only; the RPC checks). */
export async function setMemberRoleAction(formData: FormData): Promise<void> {
  const parsed = memberSchema.extend({ role: z.enum(["admin", "member"]) }).safeParse({
    clubId: formData.get("clubId"),
    userId: formData.get("userId"),
    role: formData.get("role"),
  });
  if (!parsed.success) return;
  const supabase = await createClient();
  await supabase.rpc("set_club_member_role", { p_club: parsed.data.clubId, p_user: parsed.data.userId, p_role: parsed.data.role });
  revalidatePath(`/clubs/${parsed.data.clubId}`, "layout");
}

/** Remove someone from the club (owner: anyone else; admins: members). RLS checks. */
export async function removeMemberAction(formData: FormData): Promise<void> {
  const parsed = memberSchema.safeParse({ clubId: formData.get("clubId"), userId: formData.get("userId") });
  if (!parsed.success) return;
  const supabase = await createClient();
  await supabase.from("club_memberships").delete().eq("club_id", parsed.data.clubId).eq("user_id", parsed.data.userId);
  revalidatePath(`/clubs/${parsed.data.clubId}`, "layout");
}

/** Hand the club to another member; the old owner becomes an admin. */
export async function transferOwnershipAction(_prev: ClubSettingsState, formData: FormData): Promise<ClubSettingsState> {
  const parsed = memberSchema.safeParse({ clubId: formData.get("clubId"), userId: formData.get("userId") });
  if (!parsed.success) return { error: "Pick who should own the club." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("transfer_club_ownership", { p_club: parsed.data.clubId, p_new_owner: parsed.data.userId });
  if (error) return { error: "Couldn't hand the club over. Try again." };
  revalidatePath(`/clubs/${parsed.data.clubId}`, "layout");
  return { ok: "Done. You're an admin now." };
}

/** Leave the club yourself (not the owner: they hand it over or delete it first). */
export async function leaveClubAction(_prev: ClubSettingsState, formData: FormData): Promise<ClubSettingsState> {
  const clubId = z.uuid().safeParse(formData.get("clubId"));
  const viewer = await getViewer();
  if (!clubId.success || !viewer) return { error: "Couldn't leave the club." };
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("club_memberships")
    .delete()
    .eq("club_id", clubId.data)
    .eq("user_id", viewer.id)
    .select("user_id");
  if (error || !data?.length) return { error: "Couldn't leave the club. If you own it, hand it to someone else first." };
  revalidatePath("/clubs");
  revalidatePath("/home");
  redirect("/clubs");
}

/** Delete the club for everyone (owner only; RLS checks). Typing its name confirms. */
export async function deleteClubAction(_prev: ClubSettingsState, formData: FormData): Promise<ClubSettingsState> {
  const parsed = z.object({ clubId: z.uuid(), confirm: z.string() }).safeParse({
    clubId: formData.get("clubId"),
    confirm: formData.get("confirm") ?? "",
  });
  if (!parsed.success) return { error: "Couldn't delete the club." };
  const supabase = await createClient();
  const { data: club } = await supabase.from("clubs").select("name").eq("id", parsed.data.clubId).maybeSingle();
  if (!club || parsed.data.confirm.trim() !== club.name.trim()) {
    return { fieldErrors: { confirm: "Type the club's name exactly." } };
  }
  const { data, error } = await supabase.from("clubs").delete().eq("id", parsed.data.clubId).select("id");
  if (error || !data?.length) return { error: "Couldn't delete the club. Only the owner can." };
  revalidatePath("/clubs");
  revalidatePath("/home");
  redirect("/clubs");
}

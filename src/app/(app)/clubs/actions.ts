"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { isWellFormedInviteCode, normalizeInviteCode } from "@/domain/invites";
import { createClient } from "@/lib/supabase/server";

export interface FormState {
  error?: string;
  fieldErrors?: Record<string, string>;
}

const clubSchema = z.object({
  name: z.string().trim().min(1, "Give your club a name.").max(80, "Keep it under 80 characters."),
  description: z.string().trim().max(1000, "Keep it under 1,000 characters.").optional(),
});

export async function createClubAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = clubSchema.safeParse({
    name: formData.get("name"),
    description: formData.get("description") || undefined,
  });
  if (!parsed.success) {
    return { fieldErrors: Object.fromEntries(parsed.error.issues.map((i) => [String(i.path[0]), i.message])) };
  }
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("create_club", {
    p_name: parsed.data.name,
    p_description: parsed.data.description ?? null,
  });
  if (error || !data) return { error: "Couldn't create the club. Try again." };
  revalidatePath("/home");
  redirect(`/clubs/${data}`);
}

const inviteSchema = z.object({
  clubId: z.uuid(),
  role: z.enum(["member", "admin"]),
  days: z.coerce.number().int().min(1).max(90),
});

export async function createInviteAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = inviteSchema.safeParse({
    clubId: formData.get("clubId"),
    role: formData.get("role") ?? "member",
    days: formData.get("days") ?? 7,
  });
  if (!parsed.success) return { error: "Invalid invite settings." };
  const supabase = await createClient();
  const { error } = await supabase.from("club_invites").insert({
    club_id: parsed.data.clubId,
    role: parsed.data.role,
    expires_at: new Date(Date.now() + parsed.data.days * 86_400_000).toISOString(),
  });
  // RLS rejects non-admins, and admin invites from anyone but the owner.
  if (error) return { error: "You can't create that invite." };
  revalidatePath(`/clubs/${parsed.data.clubId}`);
  return {};
}

export async function revokeInviteAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("inviteId"));
  const clubId = z.uuid().parse(formData.get("clubId"));
  const supabase = await createClient();
  await supabase.from("club_invites").update({ revoked_at: new Date().toISOString() }).eq("id", id);
  revalidatePath(`/clubs/${clubId}`);
}

const clubBookStatusSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  status: z.enum(["current", "upcoming", "finished", "remove"]),
});

/** Admins move a club book between up next, reading now and finished. */
export async function setClubBookStatusAction(formData: FormData) {
  const { clubId, clubBookId, status } = clubBookStatusSchema.parse({
    clubId: formData.get("clubId"),
    clubBookId: formData.get("clubBookId"),
    status: formData.get("status"),
  });
  const supabase = await createClient();
  if (status === "remove") {
    await supabase.from("club_books").delete().eq("id", clubBookId).eq("club_id", clubId);
  } else {
    if (status === "current") {
      await supabase
        .from("club_books")
        .update({ status: "finished" })
        .eq("club_id", clubId)
        .eq("status", "current")
        .neq("id", clubBookId);
    }
    // RLS lets only club admins change these.
    await supabase.from("club_books").update({ status }).eq("id", clubBookId).eq("club_id", clubId);
  }
  revalidatePath(`/clubs/${clubId}`);
}

/**
 * "Join with a code" on the Clubs page: takes a typed code or a pasted invite link and opens
 * the invite, which shows the club before you join.
 */
export async function joinWithCodeAction(formData: FormData) {
  const raw = String(formData.get("code") ?? "").trim();
  // A pasted link ends in /join/<code>; anything else is treated as the code itself.
  const fromLink = /\/join\/([^/?#\s]+)/i.exec(raw)?.[1];
  const code = normalizeInviteCode(fromLink ?? raw);
  if (!isWellFormedInviteCode(code)) redirect("/clubs?code=invalid");
  redirect(`/join/${code}`);
}

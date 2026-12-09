"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { isValidTimeZone, zonedLocalToUtc } from "@/domain/meetings";
import { createClient } from "@/lib/supabase/server";

export interface MeetingFormState {
  error?: string;
  fieldErrors?: Record<string, string>;
}

const optionalText = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .transform((v) => v || null);

const meetingSchema = z.object({
  clubId: z.uuid(),
  meetingId: z.union([z.literal(""), z.uuid()]),
  title: z.string().trim().min(1, "Give the meeting a name.").max(120, "Keep it under 120 characters."),
  startsLocal: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/, "Pick a date and time."),
  timezone: z.string().refine(isValidTimeZone, "Pick a time zone."),
  durationMinutes: z.coerce.number().int().min(15).max(24 * 60),
  location: optionalText(300),
  videoUrl: z
    .string()
    .trim()
    .max(500)
    .refine((v) => v === "" || /^https:\/\/\S+$/.test(v), "Video links must start with https://")
    .transform((v) => v || null),
  notes: optionalText(4000),
  clubBookId: z.union([z.literal(""), z.uuid()]).transform((v) => v || null),
});

export async function saveMeetingAction(_prev: MeetingFormState, formData: FormData): Promise<MeetingFormState> {
  const parsed = meetingSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) {
    return { fieldErrors: Object.fromEntries(parsed.error.issues.map((i) => [String(i.path[0]), i.message])) };
  }
  const m = parsed.data;
  const starts = zonedLocalToUtc(m.startsLocal, m.timezone);
  if (!starts) return { fieldErrors: { startsLocal: "Pick a date and time." } };

  const row = {
    club_id: m.clubId,
    title: m.title,
    starts_at: starts.toISOString(),
    ends_at: new Date(starts.getTime() + m.durationMinutes * 60_000).toISOString(),
    timezone: m.timezone,
    location: m.location,
    video_url: m.videoUrl,
    notes: m.notes,
    club_book_id: m.clubBookId,
  };

  const supabase = await createClient();
  let meetingId = m.meetingId;
  if (meetingId) {
    const { data, error } = await supabase.from("meetings").update(row).eq("id", meetingId).eq("club_id", m.clubId).select("id");
    if (error || !data?.length) return { error: "Only club admins can change meetings." };
  } else {
    const { data, error } = await supabase.from("meetings").insert(row).select("id").single();
    if (error || !data) return { error: "Only club admins can schedule meetings." };
    meetingId = data.id;
  }
  revalidatePath(`/clubs/${m.clubId}`);
  revalidatePath(`/clubs/${m.clubId}/meetings`);
  redirect(`/clubs/${m.clubId}/meetings/${meetingId}`);
}

export async function deleteMeetingAction(formData: FormData) {
  const clubId = z.uuid().parse(formData.get("clubId"));
  const meetingId = z.uuid().parse(formData.get("meetingId"));
  const supabase = await createClient();
  await supabase.from("meetings").delete().eq("id", meetingId).eq("club_id", clubId);
  revalidatePath(`/clubs/${clubId}`);
  revalidatePath(`/clubs/${clubId}/meetings`);
  redirect(`/clubs/${clubId}/meetings`);
}

const rsvpSchema = z.object({
  clubId: z.uuid(),
  meetingId: z.uuid(),
  response: z.enum(["going", "maybe", "not_going", "clear"]),
});

export async function rsvpAction(formData: FormData) {
  const { clubId, meetingId, response } = rsvpSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { data: claims } = await supabase.auth.getClaims();
  const userId = claims?.claims?.sub;
  if (!userId) return;
  if (response === "clear") {
    await supabase.from("meeting_rsvps").delete().eq("meeting_id", meetingId).eq("user_id", userId);
  } else {
    await supabase
      .from("meeting_rsvps")
      .upsert({ meeting_id: meetingId, user_id: userId, response }, { onConflict: "meeting_id,user_id" });
  }
  revalidatePath(`/clubs/${clubId}`);
  revalidatePath(`/clubs/${clubId}/meetings`);
  revalidatePath(`/clubs/${clubId}/meetings/${meetingId}`);
}

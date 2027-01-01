"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { INVITE_GONE, declinedNote, inviteErrorMessage, type ClubInviteOption } from "@/domain/club-invites";
import { PAST_AT_ONCE, PAST_WORDS } from "@/domain/club-past-books";
import { latestFinishBy } from "@/domain/finish-by";
import { isWellFormedInviteCode, normalizeInviteCode } from "@/domain/invites";
import type { Saved } from "@/components/ui/save-form";
import { DIDNT_SAVE } from "@/domain/shelve";
import { dayKey } from "@/domain/stats";
import { candidateSchema, upsertCandidate } from "@/lib/catalog-add";
import { getClubInviteOptions } from "@/lib/club-invites";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { trackUsage } from "@/lib/usage-stats";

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
  await trackUsage("Club.joined", { "Club.via": "created" });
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
  revalidatePath(`/clubs/${parsed.data.clubId}`, "layout");
  return {};
}

export async function revokeInviteAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("inviteId"));
  const clubId = z.uuid().parse(formData.get("clubId"));
  const supabase = await createClient();
  await supabase.from("club_invites").update({ revoked_at: new Date().toISOString() }).eq("id", id);
  revalidatePath(`/clubs/${clubId}`, "layout");
}

/** The "Invite people" picker: friends for an empty query, otherwise a search. Admins only (the database checks). */
export async function searchInviteOptionsAction(clubId: string, query: string): Promise<ClubInviteOption[]> {
  if (!z.uuid().safeParse(clubId).success) return [];
  return getClubInviteOptions(clubId, String(query ?? "").slice(0, 60));
}

/** Send someone an in-app invite to the club. They get a notification and accept or decline under Clubs. */
export async function inviteToClubAction(clubId: string, userId: string): Promise<{ error?: string }> {
  if (!z.uuid().safeParse(clubId).success || !z.uuid().safeParse(userId).success) return { error: "Couldn't send that invite. Try again." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("invite_to_club", { p_club: clubId, p_user: userId });
  if (error) return { error: inviteErrorMessage(error.message) };
  revalidatePath(`/clubs/${clubId}`, "layout");
  return {};
}

/** An admin withdraws an invite nobody has answered yet. */
export async function cancelClubInviteAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("inviteId"));
  const clubId = z.uuid().parse(formData.get("clubId"));
  const supabase = await createClient();
  await supabase.rpc("cancel_club_invite", { p_invite: id });
  revalidatePath(`/clubs/${clubId}`, "layout");
}

/** Accept or decline an invite sent to you. Accepting opens the club; a decline can be taken back. */
export async function respondToClubInviteAction(formData: FormData): Promise<Saved<string>> {
  const id = z.uuid().parse(formData.get("inviteId"));
  const accept = formData.get("answer") === "accept";
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("respond_to_club_invite", { p_invite: id, p_accept: accept });
  revalidatePath("/", "layout");
  if (error) return { error: INVITE_GONE };
  if (accept && data) {
    await trackUsage("Club.joined", { "Club.via": "in-app invite" });
    redirect(`/clubs/${data}`);
  }
  return { note: declinedNote(String(formData.get("clubName") ?? "The club")), undo: id };
}

/** Undo after Decline: the invite waits for an answer again. */
export async function undoDeclineAction(invite: string): Promise<{ error?: string }> {
  const id = z.uuid().safeParse(invite);
  if (!id.success) return { error: INVITE_GONE };
  const supabase = await createClient();
  const { error } = await supabase.rpc("undo_decline_club_invite", { p_invite: id.data });
  revalidatePath("/", "layout");
  return error ? { error: INVITE_GONE } : {};
}

const clubBookStatusSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  status: z.enum(["finished", "remove"]),
});

/** Admins mark a club book finished, or take one out of Up next. */
export async function setClubBookStatusAction(formData: FormData): Promise<{ error?: string }> {
  const { clubId, clubBookId, status } = clubBookStatusSchema.parse({
    clubId: formData.get("clubId"),
    clubBookId: formData.get("clubBookId"),
    status: formData.get("status"),
  });
  const supabase = await createClient();
  // RLS lets only club admins change these.
  const books = supabase.from("club_books");
  const { error } = await (status === "remove" ? books.delete() : books.update({ status })).eq("id", clubBookId).eq("club_id", clubId);
  // The club page and its Books page both show these.
  revalidatePath(`/clubs/${clubId}`, "layout");
  return error ? { error: DIDNT_SAVE } : {};
}

/** A month without its year says nothing. */
const readWhenSchema = z
  .object({ year: z.number().int().min(1900).max(2200).nullable(), month: z.number().int().min(1).max(12).nullable() })
  .transform((when) => (when.year ? when : { year: null, month: null }));

const pastBooksSchema = z
  .array(z.object({ book: z.union([z.object({ id: z.uuid() }), candidateSchema]), when: readWhenSchema }))
  .min(1)
  .max(PAST_AT_ONCE);

/** Admins put books the club read before Book Worms, or outside it, on its shelf. Nobody gets an alert. */
export async function addPastClubBooksAction(clubId: string, books: z.input<typeof pastBooksSchema>): Promise<{ error?: string }> {
  const club = z.uuid().safeParse(clubId);
  const picked = pastBooksSchema.safeParse(books);
  if (!club.success || !picked.success || !(await getViewer())) return { error: PAST_WORDS.notAdded };
  const supabase = await createClient();
  const rows: { book_id: string; year: number | null; month: number | null }[] = [];
  // A few at a time, so a long list doesn't crowd out everyone else's requests.
  for (let from = 0; from < picked.data.length; from += 8) {
    const some = await Promise.all(
      picked.data.slice(from, from + 8).map(async ({ book, when }) => ({ id: "id" in book ? book.id : await upsertCandidate(supabase, book), when })),
    );
    for (const { id, when } of some) {
      if (!id) return { error: PAST_WORDS.notAdded };
      rows.push({ book_id: id, ...when });
    }
  }
  const { error } = await supabase.rpc("add_past_club_books", { p_club: club.data, p_books: rows });
  if (error) return { error: PAST_WORDS.notAdded };
  revalidatePath(`/clubs/${club.data}`, "layout");
  return {};
}

const clubBookDetailsSchema = z.object({ clubId: z.uuid(), clubBookId: z.uuid(), when: readWhenSchema, favorite: z.boolean() });

/** Admins say when the club read one of its finished books, and whether it's the favorite. */
export async function setClubBookDetailsAction(input: z.input<typeof clubBookDetailsSchema>): Promise<{ error?: string }> {
  const parsed = clubBookDetailsSchema.safeParse(input);
  if (!parsed.success) return { error: DIDNT_SAVE };
  const { clubId, clubBookId, when, favorite } = parsed.data;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("club_books")
    .update({ read_year: when.year, read_month: when.month })
    .eq("id", clubBookId)
    .eq("club_id", clubId)
    .eq("status", "finished")
    .select("is_favorite")
    .maybeSingle();
  const star = error || !data ? null : data.is_favorite === favorite ? {} : await supabase.rpc("set_club_favorite", { p_club_book: clubBookId, p_on: favorite });
  revalidatePath(`/clubs/${clubId}`, "layout");
  return !star || ("error" in star && star.error) ? { error: DIDNT_SAVE } : {};
}

const startBookSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  // Emptied, there is no day.
  finishBy: z.union([z.literal("").transform(() => null), z.iso.date("Pick a day.")]),
});

/** An admin starts the winner, or another Up next book: the one being read ends for the club. */
export async function startClubBookAction(formData: FormData): Promise<{ error?: string }> {
  const parsed = startBookSchema.safeParse({ clubId: formData.get("clubId"), clubBookId: formData.get("clubBookId"), finishBy: formData.get("finishBy") ?? "" });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? DIDNT_SAVE };
  const { clubId, clubBookId, finishBy } = parsed.data;
  const wrongDay = finishBy && (await clubDayProblem(finishBy));
  if (wrongDay) return { error: wrongDay };
  const supabase = await createClient();
  const { error } = await supabase.rpc("start_club_book", { p_club_book: clubBookId, p_finish_by: finishBy });
  if (error) return { error: error.code === "42501" ? "Only the owner and admins can start a book." : DIDNT_SAVE };
  revalidatePath(`/clubs/${clubId}`, "layout");
  // Members with the book on their shelf see the club's date there.
  revalidatePath("/goals");
  return {};
}

/** Why a club can't aim to finish on that day. */
async function clubDayProblem(day: string): Promise<string | null> {
  const today = dayKey(new Date(), await getViewerTimeZone());
  return day < today ? "Pick today or a later day." : day > latestFinishBy(today) ? "Pick a day within a year." : null;
}

const clubFinishBySchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  finishBy: z.iso.date("Pick a day.").nullable(),
});

/** Admins set, change or (with null) take away the day the club aims to finish a book by. */
export async function setClubFinishByAction(input: z.infer<typeof clubFinishBySchema>): Promise<{ error?: string }> {
  const parsed = clubFinishBySchema.safeParse(input);
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Pick a day." };
  const { clubId, clubBookId, finishBy } = parsed.data;
  const wrongDay = finishBy && (await clubDayProblem(finishBy));
  if (wrongDay) return { error: wrongDay };
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("club_books")
    .update({ finish_by: finishBy })
    .eq("id", clubBookId)
    .eq("club_id", clubId)
    .select("id");
  if (error) return { error: finishBy ? "Couldn't save the date. Try again." : "Couldn't remove the date. Try again." };
  // RLS changes nothing for anyone but the club's owner and admins.
  if (data.length === 0) return { error: "Only the owner and admins can change the date." };
  revalidatePath(`/clubs/${clubId}`, "layout");
  // Members with the book on their shelf see the club's date there.
  revalidatePath("/goals");
  return {};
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

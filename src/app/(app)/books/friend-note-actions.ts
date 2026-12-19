"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { BUDDY_READ_MAX, FRIEND_NOTE_MAX, friendNoteError } from "@/domain/friend-notes";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface FriendNoteState {
  error?: string;
  /** Changes on every send, so the form can clear itself and say so. */
  sent?: number;
  message?: string;
}

const friends = z.array(z.uuid()).min(1, "Pick at least one friend.").max(20);
const body = z.string().trim().max(FRIEND_NOTE_MAX, `Notes can be ${FRIEND_NOTE_MAX} characters at most.`);

const sendSchema = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("recommend"), bookId: z.uuid(), friends, body }),
  z.object({
    kind: z.literal("spot"),
    bookId: z.uuid(),
    friends,
    body: body.min(1, "Write the note first."),
    percent: z.coerce.number().min(0, "Pick a spot in the book.").max(100, "Pick a spot in the book."),
  }),
]);

function refresh(bookId?: string) {
  if (bookId) revalidatePath(`/books/${bookId}`);
  revalidatePath("/friends");
}

/**
 * Recommend a book to friends, or leave them a note at a spot in it. One row per friend;
 * the database checks each is a friend (or a buddy in this book) and not blocked.
 */
export async function sendFriendNoteAction(_prev: FriendNoteState, form: FormData): Promise<FriendNoteState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in first." };
  const parsed = sendSchema.safeParse({
    kind: form.get("kind"),
    bookId: form.get("bookId"),
    friends: form.getAll("friend"),
    body: form.get("body") ?? "",
    percent: form.get("percent") ?? undefined,
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the form and try again." };
  const p = parsed.data;
  const supabase = await createClient();
  let sent = 0;
  let firstError: string | null = null;
  for (const friend of p.friends) {
    const { error } = await supabase.from("friend_notes").insert({
      recipient_id: friend,
      book_id: p.bookId,
      kind: p.kind,
      percent: p.kind === "spot" ? p.percent : null,
      body: p.body || null,
    });
    if (error) firstError ??= friendNoteError(error.message);
    else sent += 1;
  }
  refresh(p.bookId);
  if (sent === 0) return { error: firstError ?? "That didn't go through. Try again." };
  const who = sent === 1 ? "1 friend" : `${sent} friends`;
  return {
    sent: Date.now(),
    message: p.kind === "recommend" ? `Recommended to ${who}.` : `Note left for ${who}. They'll see it when they get there.`,
    error: firstError && sent < p.friends.length ? `Some didn't go through: ${firstError}` : undefined,
  };
}

/** Take back a note you sent, or clear one you were sent. The database refuses the rest. */
export async function deleteFriendNoteAction(noteId: string): Promise<{ error?: string }> {
  const id = z.uuid().safeParse(noteId);
  if (!id.success) return { error: "Unknown note." };
  const supabase = await createClient();
  // A sender can't read the row of a note to a friend whose shelf is hidden from them, so a
  // plain delete would quietly match nothing. The function removes it either way.
  let { error } = await supabase.rpc("delete_friend_note", { p_note: id.data });
  // Before the migration is live.
  if (error) ({ error } = await supabase.from("friend_notes").delete().eq("id", id.data));
  if (error) return { error: "Couldn't remove that. Try again." };
  refresh();
  revalidatePath("/books/[bookId]", "page");
  return {};
}

/** "Not for me": put a recommendation away. The friend isn't told. */
export async function dismissRecommendationAction(noteId: string): Promise<{ error?: string }> {
  const id = z.uuid().safeParse(noteId);
  if (!id.success) return { error: "Unknown recommendation." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("dismiss_recommendation", { p_note: id.data });
  if (error) return { error: "Couldn't put that away. Try again." };
  refresh();
  revalidatePath("/books/[bookId]", "page");
  return {};
}

const startSchema = z.object({ bookId: z.uuid(), friends: z.array(z.uuid()).min(1, "Pick at least one friend.").max(BUDDY_READ_MAX - 1, `A buddy read holds ${BUDDY_READ_MAX} readers.`) });

/** Start reading a book with friends, then go to the buddy read. */
export async function startBuddyReadAction(_prev: FriendNoteState, form: FormData): Promise<FriendNoteState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in first." };
  const parsed = startSchema.safeParse({ bookId: form.get("bookId"), friends: form.getAll("friend") });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Pick at least one friend." };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("start_buddy_read", { p_book: parsed.data.bookId, p_friends: parsed.data.friends });
  if (error || typeof data !== "string") return { error: friendNoteError(error?.message ?? "") };
  refresh(parsed.data.bookId);
  redirect(`/buddy-reads/${data}`);
}

/** Bring more friends into a buddy read you're in. */
export async function inviteToBuddyReadAction(_prev: FriendNoteState, form: FormData): Promise<FriendNoteState> {
  const parsed = z.object({ id: z.uuid(), friends: z.array(z.uuid()).min(1, "Pick at least one friend.") }).safeParse({ id: form.get("id"), friends: form.getAll("friend") });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Pick at least one friend." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("invite_to_buddy_read", { p_id: parsed.data.id, p_friends: parsed.data.friends });
  if (error) return { error: friendNoteError(error.message) };
  revalidatePath(`/buddy-reads/${parsed.data.id}`);
  return { sent: Date.now(), message: parsed.data.friends.length === 1 ? "Invitation sent." : "Invitations sent." };
}

/** Join or turn down a buddy read you were invited to. */
export async function answerBuddyReadAction(form: FormData): Promise<void> {
  const parsed = z.object({ id: z.uuid(), join: z.enum(["true", "false"]) }).safeParse({ id: form.get("id"), join: form.get("join") });
  if (!parsed.success) return;
  const supabase = await createClient();
  const join = parsed.data.join === "true";
  await supabase.rpc("answer_buddy_read", { p_id: parsed.data.id, p_join: join });
  refresh();
  revalidatePath(`/buddy-reads/${parsed.data.id}`);
  redirect(join ? `/buddy-reads/${parsed.data.id}` : "/friends");
}

/** Step out of a buddy read. */
export async function leaveBuddyReadAction(form: FormData): Promise<void> {
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return;
  const supabase = await createClient();
  await supabase.rpc("leave_buddy_read", { p_id: id.data });
  refresh();
  redirect("/friends");
}

"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { REVIEW_REPLY_MAX, replyError, type ReviewThread } from "@/domain/reviews";
import { shelfPath } from "@/domain/shelves";
import { CHEERS } from "@/domain/social";
import { getReviewThread } from "@/lib/data";
import { createClient } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

function refresh(username?: string) {
  revalidatePath("/friends");
  revalidatePath("/friends/people");
  revalidatePath("/home");
  if (username) revalidatePath(`/people/${username}`);
}

const personSchema = z.object({ userId: z.uuid(), username: z.string().max(24).optional() });

export async function sendFriendRequestAction(formData: FormData) {
  const { userId, username } = personSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { data: claims } = await supabase.auth.getClaims();
  const me = claims?.claims?.sub;
  if (!me) return;
  // If they already asked you, adding them back accepts it.
  const { data: accepted } = await supabase
    .from("friendships")
    .update({ status: "accepted" })
    .eq("requester_id", userId)
    .eq("addressee_id", me)
    .eq("status", "pending")
    .select("id");
  if (!accepted?.length) {
    const { error } = await supabase.from("friendships").insert({ addressee_id: userId });
    if (!error) await trackUsage("Friend.requested");
  }
  refresh(username);
}

const friendshipSchema = z.object({
  friendshipId: z.uuid(),
  op: z.enum(["accept", "remove"]),
  username: z.string().max(24).optional(),
});

/** Accept a request, or decline / cancel / unfriend (all of which delete the row). */
export async function respondFriendAction(formData: FormData) {
  const { friendshipId, op, username } = friendshipSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  if (op === "accept") await supabase.from("friendships").update({ status: "accepted" }).eq("id", friendshipId);
  else await supabase.from("friendships").delete().eq("id", friendshipId);
  refresh(username);
}

/** Blocking hides both people from each other everywhere and ends any friendship (enforced in the database). */
export async function blockAction(formData: FormData): Promise<{ error: string }> {
  const { userId } = personSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { error } = await supabase.from("blocks").insert({ blocked_id: userId });
  // 23505: already blocked, from another tab or the phone.
  if (error && error.code !== "23505") return { error: "Couldn't block them. Try again." };
  refresh();
  // Their profile is now hidden from you too, so leave it.
  redirect("/friends");
}

export async function unblockAction(formData: FormData) {
  const { userId } = personSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  await supabase.from("blocks").delete().eq("blocked_id", userId);
  refresh();
}

export interface ReportState {
  error?: string;
  done?: boolean;
}

const reportSchema = z.object({
  subjectType: z.enum(["user", "comment", "club", "meeting", "quote", "guestbook", "friend_note", "message", "review_reply", "shelf", "shelf_reply"]),
  subjectId: z.uuid(),
  reason: z.enum(["spam", "harassment", "hate", "sexual", "spoilers", "piracy", "other"], "Pick a reason."),
  details: z
    .string()
    .trim()
    .max(2000)
    .transform((v) => v || null),
});

export async function reportAction(_prev: ReportState, formData: FormData): Promise<ReportState> {
  const parsed = reportSchema.safeParse({
    subjectType: formData.get("subjectType"),
    subjectId: formData.get("subjectId"),
    reason: formData.get("reason"),
    details: formData.get("details") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Pick a reason." };
  const supabase = await createClient();
  const { error } = await supabase.from("reports").insert({
    subject_type: parsed.data.subjectType,
    subject_id: parsed.data.subjectId,
    reason: parsed.data.reason,
    details: parsed.data.details,
  });
  // One open report per person per thing: a repeat is already in the queue.
  if (error && error.code !== "23505") return { error: "Couldn't send the report. Try again." };
  return { done: true };
}

const resolveSchema = z.object({
  clubId: z.uuid(),
  reportId: z.uuid(),
  status: z.enum(["actioned", "dismissed"]),
  hideCommentId: z.union([z.literal(""), z.uuid()]).default(""),
  hideMessageId: z.union([z.literal(""), z.uuid()]).default(""),
});

/** Club admins close reports about their club's content, optionally hiding the comment or message. */
export async function resolveReportAction(formData: FormData) {
  const p = resolveSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  if (p.hideCommentId) {
    const { data: hidden } = await supabase
      .from("comments")
      .update({ hidden_at: new Date().toISOString() })
      .eq("id", p.hideCommentId)
      .eq("club_id", p.clubId)
      .select("id");
    // Leave the report open rather than closing it on a comment that's still showing.
    if (!hidden?.length) throw new Error("Couldn't hide that comment.");
  }
  if (p.hideMessageId) {
    // The database checks they run the club the message is in.
    const { error } = await supabase.rpc("hide_message", { p_message: p.hideMessageId, p_hidden: true });
    if (error) throw new Error("Couldn't hide that message.");
  }
  await supabase.from("reports").update({ status: p.status }).eq("id", p.reportId).eq("club_id", p.clubId);
  revalidatePath(`/clubs/${p.clubId}/reports`);
}

const cheerSchema = z
  .object({
    eventId: z.coerce.number().int().positive().optional(),
    achievementId: z.coerce.number().int().positive().optional(),
    copyId: z.uuid().optional(),
    shelfId: z.uuid().optional(),
    cheer: z.enum(CHEERS),
    on: z.enum(["true", "false"]),
  })
  .refine((v) => [v.eventId, v.achievementId, v.copyId, v.shelfId].filter((id) => id !== undefined).length === 1);

/**
 * Gives or takes back a cheer on a friend's progress, new achievement, a book they finished,
 * rated or reviewed, or a shelf they shared. The database decides whose you can cheer.
 */
export async function toggleCheerAction(formData: FormData) {
  const { eventId, achievementId, copyId, shelfId, cheer, on } = cheerSchema.parse(Object.fromEntries(formData));
  const subject =
    copyId !== undefined
      ? { user_book_id: copyId }
      : shelfId !== undefined
        ? { collection_id: shelfId }
        : eventId !== undefined
          ? { progress_event_id: eventId }
          : { user_achievement_id: achievementId! };
  const supabase = await createClient();
  if (on === "true") {
    const { error } = await supabase.from("cheers").insert({ ...subject, emoji: cheer });
    // Already cheered (double tap) is fine.
    if (error && error.code !== "23505") throw new Error("Couldn't send that cheer.");
  } else if (copyId !== undefined) {
    // A cheer on a finished book may sit on the finish itself: both go.
    await supabase.rpc("uncheer_review", { p_user_book: copyId, p_emoji: cheer });
  } else {
    const { data: claims } = await supabase.auth.getClaims();
    const me = claims?.claims?.sub;
    if (!me) return;
    const [column, id] = Object.entries(subject)[0];
    await supabase.from("cheers").delete().eq(column, id).eq("emoji", cheer).eq("from_user", me);
  }
  refresh();
  if (copyId !== undefined) refreshReviews(copyId);
  if (shelfId !== undefined) revalidatePath(shelfPath(shelfId));
}

/** A review's cheers and replies show in Activity, on its own page and on the book's. */
function refreshReviews(copyId: string) {
  revalidatePath(`/reviews/${copyId}`);
  revalidatePath("/books/[bookId]", "page");
}

/** A review with everything under it, for the thread that opens in place under a review. */
export async function loadReviewThreadAction(copyId: string): Promise<ReviewThread | null> {
  const id = z.uuid().safeParse(copyId);
  if (!id.success) return null;
  return getReviewThread(id.data);
}

export interface ReviewReplyState {
  error?: string;
  /** The thread as it stands once the reply is up. */
  thread?: ReviewThread;
}

const replySchema = z.object({
  copyId: z.uuid(),
  body: z
    .string()
    .trim()
    .min(1, "Write a reply first.")
    .max(REVIEW_REPLY_MAX, `Replies can be ${REVIEW_REPLY_MAX} characters at most.`),
});

/** Answer a friend's review (or your own thread). The database checks you may see the review. */
export async function postReviewReplyAction(copyId: string, body: string): Promise<ReviewReplyState> {
  const parsed = replySchema.safeParse({ copyId, body });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Write a reply first." };
  const supabase = await createClient();
  const { error } = await supabase.from("review_replies").insert({ user_book_id: parsed.data.copyId, body: parsed.data.body });
  if (error) return { error: replyError(error.message) };
  revalidatePath("/friends");
  refreshReviews(parsed.data.copyId);
  const thread = await getReviewThread(parsed.data.copyId);
  return thread ? { thread } : {};
}

/** Take down a reply: your own, or any reply under your review. The database refuses the rest. */
export async function deleteReviewReplyAction(replyId: string, copyId: string): Promise<{ error?: string }> {
  const ids = z.object({ replyId: z.uuid(), copyId: z.uuid() }).safeParse({ replyId, copyId });
  if (!ids.success) return { error: "Unknown reply." };
  const supabase = await createClient();
  const { data, error } = await supabase.from("review_replies").delete().eq("id", ids.data.replyId).select("id");
  if (error || !data?.length) return { error: "Couldn't remove that reply. Try again." };
  revalidatePath("/friends");
  refreshReviews(ids.data.copyId);
  return {};
}

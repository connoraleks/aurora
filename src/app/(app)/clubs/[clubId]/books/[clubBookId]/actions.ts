"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { REACTIONS, postProblem } from "@/domain/discussion";
import { PASSAGE_REACTION_KINDS } from "@/domain/passages";
import { createClient } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

export interface CommentFormState {
  error?: string;
  /** Bumped after each successful post so the form can reset. */
  posted?: number;
}

const postSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  parentId: z.union([z.literal(""), z.uuid()]).transform((v) => v || null),
  body: z.string().trim().min(1, "Write something first.").max(4000, "Keep it under 4,000 characters."),
  /** The passage it answers, when it's written under one. */
  passageId: z.union([z.literal(""), z.uuid()]).transform((v) => v || null),
  /** What a new comment is about: pages or a chapter become a passage, `book` is the discussion itself. */
  about: z.enum(["book", "pages", "chapter"]),
  fromPercent: z.coerce.number().min(0).max(100),
  anchorPercent: z.coerce.number().min(0).max(100),
  anchorLabel: z
    .string()
    .trim()
    .max(200)
    .transform((v) => v || null),
});

const path = (clubId: string, clubBookId: string) => `/clubs/${clubId}/books/${clubBookId}`;

export async function postCommentAction(_prev: CommentFormState, formData: FormData): Promise<CommentFormState> {
  const parsed = postSchema.safeParse({
    clubId: formData.get("clubId"),
    clubBookId: formData.get("clubBookId"),
    parentId: formData.get("parentId") ?? "",
    passageId: formData.get("passageId") ?? "",
    about: formData.get("about") ?? "book",
    fromPercent: formData.get("fromPercent") ?? 0,
    body: formData.get("body") ?? "",
    anchorPercent: formData.get("anchorPercent") ?? 0,
    anchorLabel: formData.get("anchorLabel") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check your comment." };
  const p = parsed.data;
  const supabase = await createClient();
  // club_id, book_id and author are filled by the database; a comment's anchor is raised to its
  // parent's and its passage's.
  const { error } =
    p.about === "book" || p.parentId || p.passageId
      ? await supabase.from("comments").insert({
          club_book_id: p.clubBookId,
          parent_id: p.parentId,
          passage_id: p.passageId,
          body: p.body,
          anchor_percent: Math.round(p.anchorPercent * 100) / 100,
          anchor_label: p.anchorLabel,
        })
      : await supabase.rpc("mark_passage", {
          p_club_book: p.clubBookId,
          p_kind: p.about,
          p_quote: null,
          p_from: p.fromPercent,
          p_to: p.anchorPercent,
          p_label: p.anchorLabel,
          p_comment: p.body,
        });
  if (error) return { error: postProblem(error.code) };
  revalidatePath(path(p.clubId, p.clubBookId));
  await trackUsage("Discussion.posted", { "Discussion.kind": p.parentId ? "reply" : "comment" });
  return { posted: Date.now() };
}

const editSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  commentId: z.uuid(),
  body: z.string().trim().min(1, "Write something first.").max(4000),
});

export async function editCommentAction(_prev: CommentFormState, formData: FormData): Promise<CommentFormState> {
  const parsed = editSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check your comment." };
  const p = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase.from("comments").update({ body: p.body }).eq("id", p.commentId);
  if (error) return { error: "Couldn't save that edit." };
  revalidatePath(path(p.clubId, p.clubBookId));
  return { posted: Date.now() };
}

const moderateSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  commentId: z.uuid(),
  op: z.enum(["delete", "hide", "unhide"]),
});

/** Authors delete their own comments (soft delete); club admins hide or unhide anyone's. */
export async function moderateCommentAction(formData: FormData) {
  const p = moderateSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const change =
    p.op === "delete"
      ? { deleted_at: new Date().toISOString() }
      : { hidden_at: p.op === "hide" ? new Date().toISOString() : null };
  await supabase.from("comments").update(change).eq("id", p.commentId);
  revalidatePath(path(p.clubId, p.clubBookId));
}

const reactionSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  commentId: z.uuid(),
  kind: z.enum(REACTIONS),
  on: z.enum(["0", "1"]),
});

/** Add or take back your reaction to a comment. The database only allows it on comments you can see. */
export async function toggleReactionAction(formData: FormData) {
  const p = reactionSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  if (p.on === "1") {
    // Tapping twice quickly would hit the primary key; that's the reaction already being there.
    await supabase.from("comment_reactions").upsert({ comment_id: p.commentId, kind: p.kind }, { onConflict: "comment_id,user_id,kind", ignoreDuplicates: true });
  } else {
    const {
      data: { user },
    } = await supabase.auth.getUser();
    if (user) await supabase.from("comment_reactions").delete().eq("comment_id", p.commentId).eq("kind", p.kind).eq("user_id", user.id);
  }
  revalidatePath(path(p.clubId, p.clubBookId));
}

const passageReactionSchema = z.object({
  clubId: z.uuid(),
  clubBookId: z.uuid(),
  passageId: z.uuid(),
  kind: z.enum(PASSAGE_REACTION_KINDS),
  on: z.enum(["0", "1"]),
});

/** Add or take back your emoji on a passage. The database only allows it on ones you can see. */
export async function togglePassageReactionAction(formData: FormData) {
  const p = passageReactionSchema.parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_passage_reaction", { p_passage: p.passageId, p_kind: p.kind, p_on: p.on === "1" });
  revalidatePath(path(p.clubId, p.clubBookId));
  if (!error && p.on === "1") await trackUsage("Discussion.posted", { "Discussion.kind": "reaction" });
}

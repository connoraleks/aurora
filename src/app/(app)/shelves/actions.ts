"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import type { ThreadReply } from "@/components/reply-thread";
import {
  SHELF_NOTE_MAX,
  SHELF_REPLY_MAX,
  SHELF_VISIBILITIES,
  shareShelfError,
  shelfMessage,
  shelfPath,
  shelfReplyError,
  suggestionError,
} from "@/domain/shelves";
import { firstName } from "@/domain/words";
import { bookIdFromForm } from "@/lib/catalog-add";
import { publicEnv } from "@/lib/env";
import { getShelfPage } from "@/lib/shelves";
import { createClient } from "@/lib/supabase/server";

/** A shelf shows on its own page, in Friends > Activity once shared, and in its owner's Library and profile. */
function refreshShelf(shelfId: string) {
  revalidatePath(shelfPath(shelfId));
  revalidatePath("/friends");
  revalidatePath("/shelf");
  revalidatePath("/people/[username]", "page");
}

const id = z.uuid();

/** Who can see one of your shelves, and whether its books are numbered. */
export async function setShelfSharingAction(shelfId: string, change: { visibility?: string; numbered?: boolean }): Promise<{ error?: string }> {
  const parsed = z
    .object({ shelfId: id, visibility: z.enum(SHELF_VISIBILITIES).optional(), numbered: z.boolean().optional() })
    .safeParse({ shelfId, ...change });
  if (!parsed.success) return { error: "Couldn't save that. Try again." };
  const { visibility, numbered } = parsed.data;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("collections")
    .update({ ...(visibility !== undefined ? { visibility } : {}), ...(numbered !== undefined ? { numbered } : {}) })
    .eq("id", parsed.data.shelfId)
    .select("id");
  if (error || !data?.length) return { error: "Couldn't save that. Try again." };
  refreshShelf(parsed.data.shelfId);
  return {};
}

/** "Share with friends": posts the shelf to Friends > Activity, once. The database stamps when. */
export async function shareShelfAction(shelfId: string): Promise<{ error?: string }> {
  const parsed = id.safeParse(shelfId);
  if (!parsed.success) return { error: shareShelfError(undefined) };
  const supabase = await createClient();
  const { data, error } = await supabase.from("collections").update({ shared_at: new Date().toISOString() }).eq("id", parsed.data).select("id");
  if (error || !data?.length) return { error: shareShelfError(error?.message) };
  refreshShelf(parsed.data);
  return {};
}

/** "Send to one friend": the shelf's link as a message in your conversation with them. */
export async function sendShelfToFriendAction(shelfId: string, friendId: string): Promise<{ error?: string; conversationId?: string }> {
  const parsed = z.object({ shelfId: id, friendId: id }).safeParse({ shelfId, friendId });
  if (!parsed.success) return { error: "Couldn't send it. Try again." };
  const shelf = await getShelfPage(parsed.data.shelfId);
  if (!shelf || shelf.viewer !== "owner" || shelf.visibility === "private") return { error: "A shelf only you can see can't be sent." };
  const supabase = await createClient();
  const { data: conversation } = await supabase.rpc("open_conversation", { p_friend: parsed.data.friendId });
  if (!conversation) return { error: "You can only message friends." };
  const url = `${publicEnv().NEXT_PUBLIC_SITE_URL.replace(/\/$/, "")}${shelfPath(shelf.id)}`;
  const { error } = await supabase.rpc("send_message", {
    p_conversation: conversation as string,
    p_body: shelfMessage(shelf.name, url),
    p_client_id: crypto.randomUUID(),
    p_reply_to: null,
    p_book: null,
  });
  if (error) return { error: "Couldn't send it. They may have messages turned off." };
  revalidatePath("/messages");
  return { conversationId: conversation as string };
}

/** Your note on one book of your shelf; empty takes it off. */
export async function setShelfNoteAction(shelfId: string, entryId: string, note: string): Promise<{ error?: string }> {
  const parsed = z.object({ shelfId: id, entryId: id, note: z.string().trim().max(SHELF_NOTE_MAX) }).safeParse({ shelfId, entryId, note });
  if (!parsed.success) return { error: `Keep the note under ${SHELF_NOTE_MAX} characters.` };
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("collection_books")
    .update({ note: parsed.data.note || null })
    .eq("collection_id", parsed.data.shelfId)
    .eq("user_book_id", parsed.data.entryId)
    .select("user_book_id");
  if (error || !data?.length) return { error: "Couldn't save the note. Try again." };
  refreshShelf(parsed.data.shelfId);
  return {};
}

/** The replies under a shelf, oldest first; null when it isn't yours to open anymore. */
export async function loadShelfRepliesAction(shelfId: string): Promise<ThreadReply[] | null> {
  const parsed = id.safeParse(shelfId);
  if (!parsed.success) return null;
  const shelf = await getShelfPage(parsed.data);
  return shelf && (shelf.viewer === "owner" || shelf.viewer === "friend") ? shelf.replies : null;
}

/** Answer a friend's shelf (or your own thread). The database checks you may. */
export async function postShelfReplyAction(shelfId: string, body: string): Promise<{ error?: string; replies?: ThreadReply[] }> {
  const parsed = z
    .object({
      shelfId: id,
      body: z
        .string()
        .trim()
        .min(1, "Write a reply first.")
        .max(SHELF_REPLY_MAX, shelfReplyError("shelf_replies_body_length")),
    })
    .safeParse({ shelfId, body });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Write a reply first." };
  const supabase = await createClient();
  const { error } = await supabase.from("shelf_replies").insert({ collection_id: parsed.data.shelfId, body: parsed.data.body });
  if (error) return { error: shelfReplyError(error.message) };
  refreshShelf(parsed.data.shelfId);
  const replies = await loadShelfRepliesAction(parsed.data.shelfId);
  return replies ? { replies } : {};
}

/** Take down a reply: your own, or any reply under your shelf. The database refuses the rest. */
export async function deleteShelfReplyAction(replyId: string, shelfId: string): Promise<{ error?: string }> {
  const parsed = z.object({ replyId: id, shelfId: id }).safeParse({ replyId, shelfId });
  if (!parsed.success) return { error: "Unknown reply." };
  const supabase = await createClient();
  const { data, error } = await supabase.from("shelf_replies").delete().eq("id", parsed.data.replyId).select("id");
  if (error || !data?.length) return { error: "Couldn't remove that reply. Try again." };
  refreshShelf(parsed.data.shelfId);
  return {};
}

/**
 * "Suggest a book" for a friend's shelf: a book of the catalog (`bookId`) or a search result
 * (`candidate`), with an optional reason. Its owner decides whether it goes on.
 */
export async function suggestShelfBookAction(formData: FormData): Promise<{ error?: string }> {
  const parsed = z
    .object({ shelfId: id, ownerName: z.string().max(80).default("They"), note: z.string().trim().max(SHELF_NOTE_MAX, `Keep the reason under ${SHELF_NOTE_MAX} characters.`) })
    .safeParse({ shelfId: formData.get("shelfId"), ownerName: formData.get("ownerName") ?? undefined, note: formData.get("note") ?? "" });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Couldn't send your suggestion. Try again." };
  const supabase = await createClient();
  const bookId = await bookIdFromForm(supabase, formData);
  if (!bookId) return { error: "Pick a book first." };
  const { error } = await supabase.from("shelf_suggestions").insert({ collection_id: parsed.data.shelfId, book_id: bookId, note: parsed.data.note || null });
  if (error) return { error: suggestionError(error.message, firstName(parsed.data.ownerName)) };
  refreshShelf(parsed.data.shelfId);
  return {};
}

/** Take back a suggestion its owner hasn't answered yet. */
export async function withdrawSuggestionAction(suggestionId: string, shelfId: string): Promise<{ error?: string }> {
  const parsed = z.object({ suggestionId: id, shelfId: id }).safeParse({ suggestionId, shelfId });
  if (!parsed.success) return { error: "Couldn't take it back. Try again." };
  const supabase = await createClient();
  const { data, error } = await supabase.from("shelf_suggestions").delete().eq("id", parsed.data.suggestionId).select("id");
  if (error || !data?.length) return { error: "Couldn't take it back. It may have been answered already." };
  refreshShelf(parsed.data.shelfId);
  return {};
}

/** The owner's answer to a suggestion: "Add to shelf" or "Not this one". */
export async function decideSuggestionAction(suggestionId: string, shelfId: string, add: boolean): Promise<{ error?: string }> {
  const parsed = z.object({ suggestionId: id, shelfId: id, add: z.boolean() }).safeParse({ suggestionId, shelfId, add });
  if (!parsed.success) return { error: "Couldn't save that. Try again." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("decide_shelf_suggestion", { p_suggestion: parsed.data.suggestionId, p_add: parsed.data.add });
  if (error) return { error: "Couldn't save that. Try again." };
  refreshShelf(parsed.data.shelfId);
  if (parsed.data.add) revalidatePath("/home");
  return {};
}

/** "Add 4 to Want to read": the shelf's books you don't have go on your list. Answers with how many did. */
export async function addShelfToListAction(shelfId: string): Promise<{ error?: string; added?: number }> {
  const parsed = id.safeParse(shelfId);
  if (!parsed.success) return { error: "Couldn't add them. Try again." };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("add_shelf_to_list", { p_shelf: parsed.data });
  if (error) return { error: "Couldn't add them. Try again." };
  refreshShelf(parsed.data);
  revalidatePath("/home");
  return { added: Number(data ?? 0) };
}

/** "Save a copy": a shelf of your own with the same books in the same order. Answers with the copy's id. */
export async function saveShelfCopyAction(shelfId: string): Promise<{ error?: string; copyId?: string }> {
  const parsed = id.safeParse(shelfId);
  if (!parsed.success) return { error: "Couldn't save a copy. Try again." };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("save_shelf_copy", { p_shelf: parsed.data });
  if (error || !data) {
    return {
      error: error?.message?.includes("up to 100")
        ? "You can have up to 100 shelves. Delete one to save a copy."
        : error?.message?.includes("shelf_copy_name")
          ? "Rename one of your copies of this shelf first."
          : "Couldn't save a copy. Try again.",
    };
  }
  refreshShelf(parsed.data);
  revalidatePath("/home");
  return { copyId: data as string };
}

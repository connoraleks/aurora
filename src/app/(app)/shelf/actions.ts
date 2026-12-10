"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { validateShelfName } from "@/domain/bookcase";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface ShelfFormState {
  error?: string;
  ok?: string;
}

function refresh(bookId?: string | null) {
  revalidatePath("/shelf");
  revalidatePath("/people/[username]", "page");
  if (bookId) revalidatePath(`/books/${bookId}`);
}

async function myShelfNames(excludeId?: string): Promise<string[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("collections").select("id, name").eq("user_id", viewer.id);
  return (data ?? []).filter((c) => c.id !== excludeId).map((c) => c.name as string);
}

/** Make a custom shelf. With a shelf entry id, the book goes straight onto it (from a book page). */
export async function createShelfAction(_prev: ShelfFormState, formData: FormData): Promise<ShelfFormState> {
  const parsed = validateShelfName(String(formData.get("name") ?? ""), await myShelfNames());
  if ("error" in parsed) return { error: parsed.error };
  const entryId = z.union([z.literal(""), z.uuid()]).catch("").parse(formData.get("entryId") ?? "");
  const bookId = z.union([z.literal(""), z.uuid()]).catch("").parse(formData.get("bookId") ?? "");

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("collections")
    .insert({ name: parsed.name })
    .select("id")
    .single();
  if (error || !data) {
    return { error: error?.message?.includes("up to 100") ? "You can have up to 100 shelves." : "Couldn't make that shelf. Try again." };
  }
  if (entryId) await supabase.from("collection_books").insert({ collection_id: data.id, user_book_id: entryId });
  refresh(bookId);
  return { ok: `Made “${parsed.name}”.` };
}

export async function renameShelfAction(_prev: ShelfFormState, formData: FormData): Promise<ShelfFormState> {
  const id = z.uuid().safeParse(formData.get("shelfId"));
  if (!id.success) return { error: "That shelf is gone." };
  const parsed = validateShelfName(String(formData.get("name") ?? ""), await myShelfNames(id.data));
  if ("error" in parsed) return { error: parsed.error };
  const description = String(formData.get("description") ?? "").trim().slice(0, 300) || null;
  const supabase = await createClient();
  const { error } = await supabase.from("collections").update({ name: parsed.name, description }).eq("id", id.data);
  if (error) return { error: "Couldn't save that. Try again." };
  refresh();
  return { ok: "Saved." };
}

export async function deleteShelfAction(formData: FormData) {
  const id = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  // Deleting a shelf only removes the grouping; the books stay on the reader's shelf.
  await supabase.from("collections").delete().eq("id", id);
  refresh();
  redirect("/shelf");
}

/** Put a book on one of your shelves, or take it off. */
export async function toggleShelfBookAction(formData: FormData) {
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const entryId = z.uuid().parse(formData.get("entryId"));
  const bookId = z.uuid().parse(formData.get("bookId"));
  const on = formData.get("on") === "true";
  const supabase = await createClient();
  if (on) {
    await supabase.from("collection_books").upsert({ collection_id: shelfId, user_book_id: entryId }, { ignoreDuplicates: true });
  } else {
    await supabase.from("collection_books").delete().eq("collection_id", shelfId).eq("user_book_id", entryId);
  }
  refresh(bookId);
}

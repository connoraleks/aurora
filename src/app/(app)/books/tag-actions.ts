"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { cleanTag, knownSpelling, tagProblem } from "@/domain/book-tags";
import { loadMyTags } from "@/lib/book-tags";
import { createClient } from "@/lib/supabase/server";

export interface TagFormState {
  error?: string;
  /** Changes with every tag added, so the form can clear its box. */
  added?: string;
}

const UNIQUE_VIOLATION = "23505";

function refresh(bookId: string) {
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
}

/**
 * Put one of your own tags on your copy of a book. A tag you already use keeps the spelling
 * you gave it, so "beach" joins "Beach". The database checks the rules again.
 */
export async function addBookTagAction(_prev: TagFormState, formData: FormData): Promise<TagFormState> {
  const entryId = z.uuid().safeParse(formData.get("entryId"));
  const bookId = z.uuid().safeParse(formData.get("bookId"));
  if (!entryId.success || !bookId.success) return { error: "Something went wrong. Reload and try again." };
  const supabase = await createClient();
  const mine = await loadMyTags(supabase);
  const onBook = mine.byEntry[entryId.data] ?? [];
  const typed = String(formData.get("tag") ?? "");
  const problem = tagProblem(typed, onBook);
  if (problem) return { error: problem };
  const tag = knownSpelling(mine.all, cleanTag(typed));
  const { error } = await supabase.from("book_tags").insert({ user_book_id: entryId.data, tag });
  if (error) {
    if (error.code === UNIQUE_VIOLATION) return { error: "This book already has that tag." };
    return { error: "Couldn't add the tag. Try again." };
  }
  refresh(bookId.data);
  return { added: `${tag} ${Date.now()}` };
}

/** Take a tag off your copy. RLS keeps this to your own tags. */
export async function removeBookTagAction(formData: FormData) {
  const entryId = z.uuid().parse(formData.get("entryId"));
  const bookId = z.uuid().parse(formData.get("bookId"));
  const tag = String(formData.get("tag") ?? "");
  if (!tag) return;
  const supabase = await createClient();
  await supabase.from("book_tags").delete().eq("user_book_id", entryId).eq("tag", tag);
  refresh(bookId);
}

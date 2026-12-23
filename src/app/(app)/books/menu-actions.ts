"use server";

import { refresh, revalidatePath } from "next/cache";
import { z } from "zod";
import type { BookMenuState } from "@/components/book-menu";
import { getMyCollections } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

/**
 * What the book menu needs about a book wherever it shows (Home, a profile, search, a club):
 * your copy of it, if it's in your library, and which of your shelves it's on. Asked for when
 * the menu opens, so pages don't carry it for every cover.
 */
export async function bookMenuStateAction(bookId: string): Promise<BookMenuState> {
  const id = z.uuid().safeParse(bookId);
  const viewer = await getViewer();
  if (!id.success || !viewer) return { entry: null, shelves: [] };
  const supabase = await createClient();
  const [{ data: row }, collections] = await Promise.all([
    supabase.from("user_books").select("id, status, stack_id").eq("user_id", viewer.id).eq("book_id", id.data).maybeSingle(),
    getMyCollections(),
  ]);
  if (!row) return { entry: null, shelves: [] };
  // A stack of one shows as a plain book: nothing to take it out of.
  let inStack = false;
  if (row.stack_id) {
    const { count } = await supabase
      .from("user_books")
      .select("id", { count: "exact", head: true })
      .eq("user_id", viewer.id)
      .eq("stack_id", row.stack_id);
    inStack = (count ?? 0) > 1;
  }
  return {
    entry: { id: row.id as string, status: row.status as string, inStack },
    shelves: collections.map((c) => ({ id: c.id, name: c.name, on: c.entryIds.includes(row.id as string) })),
  };
}

/** From the book menu: put a book that isn't in your library on it, as Want to read or Reading now. */
export async function quickShelveAction(bookId: string, status: "want_to_read" | "reading"): Promise<{ ok: boolean }> {
  const parsed = z.object({ bookId: z.uuid(), status: z.enum(["want_to_read", "reading"]) }).safeParse({ bookId, status });
  if (!parsed.success) return { ok: false };
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count, comic_kind").eq("id", parsed.data.bookId).maybeSingle();
  if (!book) return { ok: false };
  const { data: added, error } = await supabase
    .from("user_books")
    .upsert(
      { book_id: parsed.data.bookId, status: parsed.data.status, total_pages: book.page_count ?? null },
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    )
    .select("id");
  if (error) return { ok: false };
  revalidatePath(`/books/${parsed.data.bookId}`);
  revalidatePath("/shelf");
  revalidatePath("/home");
  if (added?.length) {
    await trackUsage("Book.added", { "Book.status": parsed.data.status, "Book.via": "other", "Book.kind": book.comic_kind ? "comic" : "book" });
  }
  // The page the menu was opened on (a profile, search, a club) shows it too.
  refresh();
  return { ok: true };
}

/** From the book menu: take a book out of your library, staying on the page you're on. */
export async function quickRemoveAction(formData: FormData) {
  const entryId = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  await supabase.from("user_books").delete().eq("id", entryId);
  revalidatePath("/shelf");
  revalidatePath("/home");
  refresh();
}

"use server";

import { refresh, revalidatePath } from "next/cache";
import { z } from "zod";
import { setLendingAction } from "@/app/(app)/friends/lending/actions";
import type { BookMenuState } from "@/components/book-menu";
import type { Saved } from "@/components/ui/save-form";
import type { BookCandidate } from "@/domain/book-search";
import { REMIND_FIRST, lendMenu } from "@/domain/lending";
import { DIDNT_REMOVE } from "@/domain/shelve";
import { candidateSchema, upsertCandidate } from "@/lib/catalog-add";
import { getMyCollections, getMySettings } from "@/lib/data";
import { getMyBorrowing, getMyLending } from "@/lib/lending";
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
  const [{ data: row }, collections, lending, borrowing] = await Promise.all([
    supabase.from("user_books").select("id, status, format, stack_id").eq("user_id", viewer.id).eq("book_id", id.data).maybeSingle(),
    getMyCollections(),
    getMyLending(),
    getMyBorrowing(),
  ]);
  if (!row) return { entry: null, shelves: collections.map((c) => ({ id: c.id, name: c.name, on: false })) };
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
    entry: { id: row.id as string, status: row.status as string, inStack, lend: lendMenu({ id: row.id as string, bookId: id.data, status: row.status as string, format: row.format as string | null }, lending, borrowing) },
    shelves: collections.map((c) => ({ id: c.id, name: c.name, on: c.entryIds.includes(row.id as string) })),
  };
}

/**
 * The same for a book found in a catalog, which has no page here until somebody opens it: it
 * gets its entry first, as opening its page would, so every row of the menu can act on it.
 */
export async function candidateMenuStateAction(candidate: BookCandidate): Promise<{ bookId: string; state: BookMenuState } | null> {
  const parsed = candidateSchema.safeParse(candidate);
  if (!parsed.success || !(await getViewer())) return null;
  const bookId = await upsertCandidate(await createClient(), parsed.data);
  return bookId ? { bookId, state: await bookMenuStateAction(bookId) } : null;
}

/**
 * From the book menu: put a book that isn't in your library on it, as Want to read, Reading now
 * or Read. A book read before it was added has no date, and adds no reading time.
 */
export async function quickShelveAction(bookId: string, status: "want_to_read" | "reading" | "finished"): Promise<{ ok: boolean }> {
  const parsed = z.object({ bookId: z.uuid(), status: z.enum(["want_to_read", "reading", "finished"]) }).safeParse({ bookId, status });
  if (!parsed.success) return { ok: false };
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count, comic_kind").eq("id", parsed.data.bookId).maybeSingle();
  if (!book) return { ok: false };
  const { data: added, error } = await supabase
    .from("user_books")
    .upsert(
      // A past read goes through finish_book_earlier: straight to Read would stamp today's date.
      { book_id: parsed.data.bookId, status: parsed.data.status === "finished" ? "want_to_read" : parsed.data.status, total_pages: book.page_count ?? null },
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    )
    .select("id");
  if (error) return { ok: false };
  if (parsed.data.status === "finished" && added?.length) {
    const { error: unfinished } = await supabase.rpc("finish_book_earlier", { p_user_book: added[0].id, p_finished_on: null });
    if (unfinished) return { ok: false };
  }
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

/**
 * From the book menu: put your copy on the lending shelf, with the reminder every copy starts
 * with, or take it off again (its Undo). `hidden`: your library is set to Only me, so no friend sees it yet.
 */
export async function quickLendAction(entryId: string, bookId: string, on: boolean): Promise<{ error?: string; hidden?: boolean }> {
  const form = new FormData();
  form.set("copy", entryId);
  form.set("bookId", bookId);
  form.set("on", String(on));
  form.set("days", String(REMIND_FIRST));
  const { error } = await setLendingAction(form);
  if (error) return { error };
  // The page the menu was opened on (Home, a profile, search) shows it too.
  refresh();
  return { hidden: on && (await getMySettings()).shelf_visibility === "only_me" };
}

/** From the book menu: take a book out of your library, staying on the page you're on. */
export async function quickRemoveAction(formData: FormData): Promise<Saved> {
  const entryId = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  const { error } = await supabase.from("user_books").delete().eq("id", entryId);
  if (error) return { error: DIDNT_REMOVE };
  revalidatePath("/shelf");
  revalidatePath("/home");
  refresh();
  return {};
}

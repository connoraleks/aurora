"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import type { Saved } from "@/components/ui/save-form";
import type { ShelfPick } from "@/domain/add-to-shelf";
import { DIDNT_SAVE, MOVE_AT_ONCE, type MovedBook } from "@/domain/shelve";
import { stackName, validateShelfName, type BookcaseEntry } from "@/domain/bookcase";
import { FORMATS } from "@/domain/settings";
import { getMyShelf } from "@/lib/data";
import { fillLibraryGenres } from "@/lib/genre-catch-up";
import { createClient, getViewer } from "@/lib/supabase/server";
import { addToWantToReadAction } from "./discover/actions";

export interface ShelfFormState {
  error?: string;
  ok?: string;
  /** The shelf just made. */
  shelf?: { id: string; name: string };
}

function refresh(bookId?: string | null) {
  revalidatePath("/shelf");
  revalidatePath("/people/[username]", "page");
  // A shelf's own page shows its name, books and order too.
  revalidatePath("/shelves/[id]", "page");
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
  const shelf = { id: data.id as string, name: parsed.name };
  if (entryId) {
    const { error: left } = await supabase.from("collection_books").insert({ collection_id: shelf.id, user_book_id: entryId });
    if (left) {
      refresh(bookId);
      return { ok: `Made “${shelf.name}”, but the book didn't go on it. Try again from its menu.`, shelf };
    }
  }
  refresh(bookId);
  return { ok: `Made “${shelf.name}”.`, shelf };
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
export async function toggleShelfBookAction(formData: FormData): Promise<Saved> {
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const entryId = z.uuid().parse(formData.get("entryId"));
  const bookId = z.uuid().parse(formData.get("bookId"));
  const on = formData.get("on") === "true";
  const supabase = await createClient();
  const { error } = on
    ? await supabase.from("collection_books").upsert({ collection_id: shelfId, user_book_id: entryId }, { ignoreDuplicates: true })
    : await supabase.from("collection_books").delete().eq("collection_id", shelfId).eq("user_book_id", entryId);
  refresh(bookId);
  return error ? { error: DIDNT_SAVE } : {};
}

const idList = z.array(z.uuid()).min(1).max(2000);

function ids(formData: FormData, key = "entryIds"): string[] {
  return idList.parse(JSON.parse(String(formData.get(key) ?? "[]")));
}

/** Your books for "Add books" on an open shelf, asked for when it opens: a library can hold thousands. */
export async function shelfPicksAction(): Promise<ShelfPick[]> {
  return (await getMyShelf()).map((e) => ({
    id: e.id,
    status: e.status,
    book: { title: e.book.title, authors: e.book.authors, series_name: e.series_name ?? e.book.series_name, cover: e.book.cover_url },
  }));
}

/**
 * Move books to another status (drag onto a section, or several selected at once). Several
 * books moved to Read count as read before, date unknown, as after an import; one book's
 * page can set the real date. RLS keeps this to the reader's own books. Answers with how each
 * stood, for undoMovesAction.
 */
export async function moveBooksAction(formData: FormData): Promise<{ ok: boolean; moves: MovedBook[] }> {
  const entryIds = ids(formData);
  const status = z.enum(["want_to_read", "reading", "finished", "did_not_finish"]).parse(formData.get("status"));
  // Read on this day (a book dropped on a year); none = date unknown.
  const finishedOn = z.union([z.literal(""), z.iso.date()]).parse(formData.get("finishedOn") ?? "") || null;
  const supabase = await createClient();
  const moves: MovedBook[] = [];
  let ok = true;
  for (let from = 0; ok && from < entryIds.length; from += MOVE_AT_ONCE) {
    const { data, error } = await supabase.rpc("move_books", {
      p_user_books: entryIds.slice(from, from + MOVE_AT_ONCE),
      p_status: status,
      p_finished_on: finishedOn,
    });
    ok = !error;
    moves.push(...((data ?? []) as MovedBook[]));
  }
  refresh();
  revalidatePath("/home");
  // Books that are all gone (removed on the phone since) moved nowhere.
  return { ok: ok && moves.length > 0, moves };
}

const movedBooks = z.array(z.object({ id: z.uuid(), point: z.record(z.string(), z.unknown()) })).min(1).max(MOVE_AT_ONCE);

/** Undo for moveBooksAction: at most MOVE_AT_ONCE of its books, each back where it stood. */
export async function undoMovesAction(moves: MovedBook[]): Promise<{ ok: boolean }> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("undo_move_books", { p_moves: movedBooks.parse(moves) });
  refresh();
  revalidatePath("/home");
  return { ok: !error };
}

/** How many books one request names: their ids go in its address. */
const AT_ONCE = 200;

/**
 * Say how you read several books, or that you haven't said (an empty format). Answers with what
 * they were before, for Undo: the books by the format they had ("" for none).
 */
export async function setFormatAction(formData: FormData): Promise<{ ok: boolean; was: Record<string, string[]> }> {
  const entryIds = ids(formData);
  const format = z.union([z.literal(""), z.enum(FORMATS)]).parse(formData.get("format") ?? "") || null;
  const supabase = await createClient();
  const was: Record<string, string[]> = {};
  let ok = true;
  for (let from = 0; ok && from < entryIds.length; from += AT_ONCE) {
    const some = entryIds.slice(from, from + AT_ONCE);
    const { data, error } = await supabase.from("user_books").select("id, format").in("id", some).returns<{ id: string; format: string | null }[]>();
    const saved = error ? { error } : await supabase.from("user_books").update({ format }).in("id", some);
    ok = !saved.error;
    if (ok) for (const row of data ?? []) (was[row.format ?? ""] ??= []).push(row.id);
  }
  refresh();
  revalidatePath("/home");
  return { ok, was };
}

/** Put several books on one of your shelves. */
export async function addBooksToShelfAction(formData: FormData): Promise<{ ok: boolean }> {
  const entryIds = ids(formData);
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  const { error } = await supabase
    .from("collection_books")
    .upsert(entryIds.map((id) => ({ collection_id: shelfId, user_book_id: id })), { ignoreDuplicates: true });
  refresh();
  return { ok: !error };
}

/** A book's place on a shelf: where it stood, your note on it and the friend who suggested it. */
const shelfPlace = z.object({
  user_book_id: z.uuid(),
  note: z.string().nullable(),
  suggested_by: z.uuid().nullable(),
  position: z.number().int(),
  added_at: z.string(),
});
type ShelfPlace = z.infer<typeof shelfPlace>;

/** Take books off one of your shelves. They stay in your library. Answers with their places, for Undo. */
export async function takeOffShelfAction(formData: FormData): Promise<{ ok: boolean; was: ShelfPlace[] }> {
  const entryIds = ids(formData);
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("collection_books")
    .delete()
    .eq("collection_id", shelfId)
    .in("user_book_id", entryIds)
    .select("user_book_id, note, suggested_by, position, added_at")
    .returns<ShelfPlace[]>();
  refresh();
  return { ok: !error, was: data ?? [] };
}

/** Undo for takeOffShelfAction: the books go back where they stood, with their notes. */
export async function putBackOnShelfAction(shelfId: string, places: ShelfPlace[]): Promise<{ ok: boolean }> {
  const id = z.uuid().parse(shelfId);
  const rows = z.array(shelfPlace).min(1).parse(places);
  const supabase = await createClient();
  const { error } = await supabase
    .from("collection_books")
    .upsert(rows.map((row) => ({ collection_id: id, ...row })), { ignoreDuplicates: true });
  refresh();
  return { ok: !error };
}

/**
 * A book found in the catalog, straight onto one of your shelves. One that's new to your library
 * goes on Want to read; one you have already stays where it is. Returns your copy's id.
 */
export async function addCandidateToShelfAction(formData: FormData): Promise<{ entryId: string | null }> {
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const viewer = await getViewer();
  const bookId = viewer && (await addToWantToReadAction(formData));
  if (!viewer || !bookId) return { entryId: null };
  const supabase = await createClient();
  const { data: copy } = await supabase.from("user_books").select("id").eq("user_id", viewer.id).eq("book_id", bookId).maybeSingle();
  if (!copy) return { entryId: null };
  const { error } = await supabase.from("collection_books").upsert({ collection_id: shelfId, user_book_id: copy.id }, { ignoreDuplicates: true });
  refresh(bookId);
  return { entryId: error ? null : (copy.id as string) };
}

/** Take several books out of your library, with their history, ratings and reviews. */
export async function removeBooksAction(formData: FormData): Promise<{ ok: boolean }> {
  const entryIds = ids(formData);
  const supabase = await createClient();
  const { error } = await supabase.from("user_books").delete().in("id", entryIds);
  refresh();
  revalidatePath("/home");
  return { ok: !error };
}

/**
 * Stack books together (drag a cover onto another and hold, or Select → Stack). Into the
 * stack named by stackId, else the stack the first book (the one dropped on) is already in,
 * else a new stack named after the series or author they share.
 */
export async function stackBooksAction(formData: FormData): Promise<{ ok: boolean; stackId?: string; made?: boolean }> {
  const entryIds = ids(formData);
  if (entryIds.length < 1) return { ok: false };
  const supabase = await createClient();
  let stackId = z.union([z.literal(""), z.uuid()]).catch("").parse(formData.get("stackId") ?? "") || null;
  let name: string | null = null;
  if (!stackId) {
    const { data } = await supabase
      .from("user_books")
      .select("id, stack_id, status, rating, finished_on, updated_at, book:books!inner(title, authors, series_name, series_position)")
      .in("id", entryIds);
    const rows = (data ?? []) as unknown as (BookcaseEntry & { id: string; stack_id: string | null })[];
    stackId = rows.find((r) => r.id === entryIds[0])?.stack_id ?? null;
    name = stackName(rows);
  }
  const { data, error } = await supabase.rpc("stack_books", { p_entries: entryIds, p_name: name, p_stack: stackId });
  refresh();
  return error ? { ok: false } : { ok: true, stackId: data as string, made: !stackId };
}

/**
 * Undo for a book taken out of a stack: `entryIds` are the stack's books as they stood. A stack
 * that came apart (it had two) is made again, with a name typed for it kept.
 */
export async function restackAction(formData: FormData): Promise<{ ok: boolean }> {
  const entryIds = ids(formData);
  const was = z.uuid().parse(formData.get("stackId"));
  const supabase = await createClient();
  const [{ data: stack }, { data }] = await Promise.all([
    supabase.from("book_stacks").select("id").eq("id", was).maybeSingle(),
    supabase
      .from("user_books")
      .select("id, status, rating, finished_on, updated_at, book:books!inner(title, authors, series_name, series_position)")
      .in("id", entryIds),
  ]);
  const name = String(formData.get("name") ?? "").trim().slice(0, 60);
  const { data: id, error } = await supabase.rpc("stack_books", { p_entries: entryIds, p_name: name, p_stack: stack?.id ?? null });
  if (!error) {
    if (!stack && name !== stackName((data ?? []) as unknown as BookcaseEntry[]))
      await supabase.from("book_stacks").update({ name, auto_name: false }).eq("id", id as string);
    if (formData.get("ordered") === "true") await supabase.rpc("reorder_stack", { p_stack: id as string, p_entries: entryIds });
  }
  refresh();
  return { ok: !error };
}

/** Take books out of their stack (a stack left with one book comes apart on its own). */
export async function unstackBooksAction(formData: FormData): Promise<{ ok: boolean }> {
  const supabase = await createClient();
  const { error } = await supabase.from("user_books").update({ stack_id: null }).in("id", ids(formData));
  refresh();
  return { ok: !error };
}

/** Rename a stack (from its page); a name typed here sticks, an empty one names it after its books again. */
export async function renameStackAction(formData: FormData) {
  const stackId = z.uuid().parse(formData.get("stackId"));
  const name = String(formData.get("name") ?? "").trim().slice(0, 60);
  const supabase = await createClient();
  // An empty name goes back to naming the stack after its books (series, else author).
  const { error } = await supabase
    .from("book_stacks")
    .update(name ? { name, auto_name: false } : { auto_name: true })
    .eq("id", stackId);
  if (error && name) await supabase.from("book_stacks").update({ name }).eq("id", stackId);
  refresh();
}

/** Take a whole stack apart; its books stay in your Library. */
export async function deleteStackAction(formData: FormData) {
  const stackId = z.uuid().parse(formData.get("stackId"));
  const supabase = await createClient();
  await supabase.from("book_stacks").delete().eq("id", stackId);
  refresh();
  redirect("/shelf");
}

/** Save your own order of the books in one Library section (drag a cover onto another). */
export async function reorderLibraryAction(formData: FormData): Promise<{ ok: boolean }> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("reorder_library", { p_entries: ids(formData) });
  refresh();
  revalidatePath("/home");
  return { ok: !error };
}

/** Save your own order of the one Read shelf ("Group by Status"); the year shelves keep theirs. */
export async function reorderReadShelfAction(formData: FormData): Promise<{ ok: boolean }> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("reorder_read_shelf", { p_entries: ids(formData) });
  refresh();
  return { ok: !error };
}

/** Save your own order of the books inside one stack (drag a cover onto another on its page). */
export async function reorderStackAction(formData: FormData): Promise<{ ok: boolean }> {
  const stackId = z.uuid().parse(formData.get("stackId"));
  const supabase = await createClient();
  const { error } = await supabase.rpc("reorder_stack", { p_stack: stackId, p_entries: ids(formData) });
  refresh();
  return { ok: !error };
}

/** Save the order of the books on a custom shelf (drag a cover onto another). */
export async function reorderShelfBooksAction(formData: FormData): Promise<{ ok: boolean }> {
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  const { error } = await supabase.rpc("reorder_collection_books", { p_collection: shelfId, p_entries: ids(formData) });
  refresh();
  return { ok: !error };
}

/** Save the order of your shelves (Reorder shelves, in the shelf menu). */
export async function reorderShelvesAction(formData: FormData): Promise<{ ok: boolean }> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("reorder_collections", { p_ids: ids(formData, "shelfIds") });
  refresh();
  return { ok: !error };
}

/**
 * "Group by Genre" with books the catalog was never asked about: looks a few of them up.
 * The Library calls it again while `remaining` is above 0 and the last call checked some.
 */
export async function fillGenresAction(): Promise<{ checked: number; remaining: number }> {
  const viewer = await getViewer();
  if (!viewer) return { checked: 0, remaining: 0 };
  const { checked, remaining } = await fillLibraryGenres(await createClient(), viewer.id);
  if (checked > 0) {
    revalidatePath("/shelf");
    // Your own profile shows the same shelves when it's arranged by genre.
    revalidatePath("/people/[username]", "page");
  }
  return { checked, remaining };
}

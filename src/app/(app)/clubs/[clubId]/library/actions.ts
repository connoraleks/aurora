"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { explained, MAX_COPIES } from "@/domain/book-lending";
import { LIBRARY_ADD_ERRORS } from "@/domain/club-library";
import { preferredLanguage } from "@/domain/covers";
import { addToClubLibrary, libraryAddSchema } from "@/lib/club-library";
import { RATE_LIMITED_MESSAGE, withinRateLimit } from "@/lib/rate-limit";
import { createClient, getViewer } from "@/lib/supabase/server";

function refresh(clubId: string) {
  revalidatePath(`/clubs/${clubId}/library`);
  revalidatePath(`/clubs/${clubId}`);
}

/** "Add" on a free book. Any member may; the database checks. */
export async function addFreeBookAction(clubId: string, book: unknown): Promise<{ error?: string }> {
  const club = z.uuid().safeParse(clubId);
  const input = libraryAddSchema.safeParse(book);
  if (!club.success || !input.success) return { error: LIBRARY_ADD_ERRORS.failed };
  if (!(await getViewer())) return { error: "Sign in first." };
  const supabase = await createClient();
  if (!(await withinRateLimit(supabase, "book_search"))) return { error: RATE_LIMITED_MESSAGE };
  const added = await addToClubLibrary(supabase, club.data, input.data, preferredLanguage((await headers()).get("accept-language")));
  if ("error" in added) return { error: LIBRARY_ADD_ERRORS[added.error] };
  refresh(club.data);
  return {};
}

/** Takes a free book out of the library: whoever added it, or an admin. */
export async function removeFreeBookAction(formData: FormData): Promise<{ error?: string }> {
  const ids = z.object({ clubId: z.uuid(), bookId: z.uuid() }).safeParse({ clubId: formData.get("clubId"), bookId: formData.get("bookId") });
  if (!ids.success) return { error: LIBRARY_ADD_ERRORS.failed };
  const { clubId, bookId } = ids.data;
  const supabase = await createClient();
  const { data, error } = await supabase.from("club_library_books").delete().eq("club_id", clubId).eq("book_id", bookId).select("book_id");
  if (error || !data.length) return { error: "Couldn't remove it. Only an admin or the member who added it can." };
  refresh(clubId);
  redirect(`/clubs/${clubId}/library`);
}

export type LendingOp = "borrow" | "return" | "ask_back" | "copies";
export interface LendingState {
  error?: string;
}

const lendingSchema = z.object({
  op: z.enum(["borrow", "return", "ask_back", "copies"]),
  /** The shared file, or for "return" and "ask_back" the loan. */
  id: z.uuid(),
  clubId: z.uuid(),
  bookId: z.uuid(),
  copies: z.coerce.number().int().min(1).max(MAX_COPIES).optional(),
});

const LENDING_FAILED = "That didn't work. Try again in a moment.";

/**
 * Borrow a clubmate's book, give it back, ask for yours back, or say how many copies you own. The
 * database checks who may and counts the copies. The iPhone hears of it the next time it's online,
 * and that is where the book opens.
 */
export async function lendingAction(_prev: LendingState, form: FormData): Promise<LendingState> {
  const parsed = lendingSchema.safeParse(Object.fromEntries(form));
  if (!parsed.success) return { error: LENDING_FAILED };
  if (!(await getViewer())) return { error: "Sign in first." };
  const { op, id, clubId, bookId, copies } = parsed.data;
  const supabase = await createClient();
  const run = async () => {
    switch (op) {
      case "borrow":
        return supabase.rpc("borrow_book_file", { p_file: id, p_club: clubId });
      case "return":
        return supabase.rpc("return_book_file", { p_loan: id });
      case "ask_back":
        return supabase.rpc("recall_book_file", { p_loan: id });
      case "copies":
        return supabase.rpc("set_shared_copies", { p_file: id, p_copies: copies ?? 1 });
    }
  };
  const { error } = await run();
  if (error) return { error: explained(error.message) ?? LENDING_FAILED };
  if (op === "borrow") {
    // It goes with the rest of what you read. A book that is in your library stays as it is.
    const { data: book } = await supabase.from("books").select("page_count").eq("id", bookId).maybeSingle();
    const { error: unshelved } = await supabase
      .from("user_books")
      .upsert({ book_id: bookId, status: "want_to_read", total_pages: book?.page_count ?? null }, { onConflict: "user_id,book_id", ignoreDuplicates: true });
    if (unshelved) console.warn("A borrowed book didn't reach the library", unshelved.message);
    revalidatePath("/shelf");
    revalidatePath(`/books/${bookId}`);
  }
  refresh(clubId);
  return {};
}

/** Takes a member's book out of this club's library: its owner, or an admin. */
export async function stopSharingAction(form: FormData): Promise<{ error?: string }> {
  const ids = z.object({ clubId: z.uuid(), file: z.uuid() }).safeParse({ clubId: form.get("clubId"), file: form.get("file") });
  if (!ids.success) return { error: LENDING_FAILED };
  const supabase = await createClient();
  const { error } = await supabase.rpc("stop_sharing_file", { p_file: ids.data.file, p_club: ids.data.clubId });
  if (error) return { error: explained(error.message) ?? LENDING_FAILED };
  refresh(ids.data.clubId);
  return {};
}

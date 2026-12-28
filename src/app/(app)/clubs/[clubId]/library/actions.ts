"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { explained, MAX_COPIES, OFFLINE_DAYS } from "@/domain/book-lending";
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

export type LendingOp = "ask" | "cancel" | "yes" | "no" | "ask_back" | "copies";
export interface LendingState {
  error?: string;
}

const lendingSchema = z.object({
  op: z.enum(["ask", "cancel", "yes", "no", "ask_back", "copies"]),
  /** The shared file, or for "yes" and "no" the question. */
  id: z.uuid(),
  clubId: z.uuid(),
  copies: z.coerce.number().int().min(1).max(MAX_COPIES).optional(),
  days: z.coerce.number().refine((n) => (OFFLINE_DAYS as readonly number[]).includes(n)).optional(),
  reader: z.uuid().optional(),
});

const LENDING_FAILED = "That didn't work. Try again in a moment.";

/**
 * Ask to take a clubmate's book offline, answer when they ask you, ask for yours back, or say how
 * many copies you own. The database checks who may and counts the copies. Opening a book needs no
 * asking, and happens in the iPhone app.
 */
export async function lendingAction(_prev: LendingState, form: FormData): Promise<LendingState> {
  const parsed = lendingSchema.safeParse(Object.fromEntries(form));
  if (!parsed.success) return { error: LENDING_FAILED };
  if (!(await getViewer())) return { error: "Sign in first." };
  const { op, id, clubId, copies, days, reader } = parsed.data;
  const supabase = await createClient();
  const run = async () => {
    switch (op) {
      case "ask":
        return supabase.rpc("ask_for_offline", { p_file: id, p_days: days ?? OFFLINE_DAYS[0] });
      case "cancel":
        return supabase.rpc("cancel_offline_request", { p_file: id });
      case "yes":
      case "no":
        return supabase.rpc("answer_offline_request", { p_request: id, p_yes: op === "yes" });
      case "ask_back":
        return supabase.rpc("ask_for_file_back", { p_file: id, p_reader: reader });
      case "copies":
        return supabase.rpc("set_shared_copies", { p_file: id, p_copies: copies ?? 1 });
    }
  };
  const { error } = await run();
  if (error) return { error: explained(error.message) ?? LENDING_FAILED };
  refresh(clubId);
  return {};
}

/** Takes a member's book out of a club's library: its owner, or an admin. With no club, one of your own out of all of them. */
export async function stopSharingAction(form: FormData): Promise<{ error?: string }> {
  const ids = z.object({ clubId: z.uuid().optional(), file: z.uuid() }).safeParse(Object.fromEntries(form));
  if (!ids.success) return { error: LENDING_FAILED };
  const supabase = await createClient();
  const { error } = await supabase.rpc("stop_sharing_file", { p_file: ids.data.file, p_club: ids.data.clubId });
  if (error) return { error: explained(error.message) ?? LENDING_FAILED };
  if (ids.data.clubId) refresh(ids.data.clubId);
  else revalidatePath("/", "layout");
  return {};
}

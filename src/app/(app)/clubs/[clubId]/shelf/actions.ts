"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { SHELF_ADD_ERRORS } from "@/domain/club-shelf";
import { preferredLanguage } from "@/domain/covers";
import { addToClubShelf, shelfAddSchema } from "@/lib/club-shelf";
import { RATE_LIMITED_MESSAGE, withinRateLimit } from "@/lib/rate-limit";
import { createClient, getViewer } from "@/lib/supabase/server";

function refresh(clubId: string) {
  revalidatePath(`/clubs/${clubId}/shelf`);
  revalidatePath(`/clubs/${clubId}`);
}

/** "Add" on a free book. Any member may; the database checks. */
export async function addFreeBookAction(clubId: string, book: unknown): Promise<{ error?: string }> {
  const club = z.uuid().safeParse(clubId);
  const input = shelfAddSchema.safeParse(book);
  if (!club.success || !input.success) return { error: SHELF_ADD_ERRORS.failed };
  if (!(await getViewer())) return { error: "Sign in first." };
  const supabase = await createClient();
  if (!(await withinRateLimit(supabase, "book_search"))) return { error: RATE_LIMITED_MESSAGE };
  const added = await addToClubShelf(supabase, club.data, input.data, preferredLanguage((await headers()).get("accept-language")));
  if ("error" in added) return { error: SHELF_ADD_ERRORS[added.error] };
  refresh(club.data);
  return {};
}

/** Takes a free book off the shelf: whoever added it, or an admin. */
export async function removeFreeBookAction(formData: FormData): Promise<{ error?: string }> {
  const ids = z.object({ clubId: z.uuid(), bookId: z.uuid() }).safeParse({ clubId: formData.get("clubId"), bookId: formData.get("bookId") });
  if (!ids.success) return { error: SHELF_ADD_ERRORS.failed };
  const { clubId, bookId } = ids.data;
  const supabase = await createClient();
  const { data, error } = await supabase.from("club_shelf_books").delete().eq("club_id", clubId).eq("book_id", bookId).select("book_id");
  if (error || !data.length) return { error: "Couldn't remove it. Only an admin or the member who added it can." };
  refresh(clubId);
  redirect(`/clubs/${clubId}/shelf`);
}

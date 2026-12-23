"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { OPEN_LIBRARY_COVER } from "@/domain/covers";
import { isUploadedCover, staleUploads, uploadedCoverPrefix } from "@/domain/uploaded-covers";
import { publicEnv } from "@/lib/env";
import { safeNextPath } from "@/lib/safe-next";
import { createClient, getViewer } from "@/lib/supabase/server";

type Supabase = Awaited<ReturnType<typeof createClient>>;

/** Removes the reader's uploaded covers that none of their books use any more. */
async function removeUnusedUploads(supabase: Supabase, userId: string) {
  const prefix = uploadedCoverPrefix(publicEnv().NEXT_PUBLIC_SUPABASE_URL, userId);
  const [{ data: files }, { data: rows }] = await Promise.all([
    supabase.storage.from("covers").list(userId),
    supabase.from("user_books").select("cover_url").eq("user_id", userId).like("cover_url", `${prefix}%`),
  ]);
  const stale = staleUploads((files ?? []).map((f) => f.name), (rows ?? []).map((r) => r.cover_url as string | null), prefix);
  if (stale.length) await supabase.storage.from("covers").remove(stale.map((f) => `${userId}/${f}`));
}

/**
 * Cover art the browser just uploaded to covers/<user id>/ for the reader's own copy.
 * Returns an error message, or null when it saved.
 */
export async function saveUploadedCoverAction(bookId: string, url: string): Promise<string | null> {
  const viewer = await getViewer();
  if (!viewer) return "Sign in again.";
  if (!z.uuid().safeParse(bookId).success || !isUploadedCover(url, publicEnv().NEXT_PUBLIC_SUPABASE_URL, viewer.id)) {
    return "That photo didn't upload properly. Try again.";
  }
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_my_book_cover", { p_book: bookId, p_cover_url: url });
  if (error) return "Couldn't save that cover. Try again.";
  await removeUnusedUploads(supabase, viewer.id).catch(() => undefined);
  revalidatePath("/", "layout");
  return null;
}

const schema = z.object({
  bookId: z.uuid(),
  // Empty goes back to the book's cover.
  coverUrl: z.union([z.literal(""), z.string().regex(OPEN_LIBRARY_COVER)]),
});

/** Cover art for the reader's own copy: their shelf, bookcase and activity show it. */
export async function chooseCoverAction(formData: FormData) {
  const parsed = schema.safeParse({ bookId: formData.get("bookId"), coverUrl: formData.get("coverUrl") ?? "" });
  if (!parsed.success) redirect("/shelf");
  const { bookId, coverUrl } = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_my_book_cover", { p_book: bookId, p_cover_url: coverUrl || null });
  if (error) redirect(`/books/${bookId}/cover?error=1`);
  // A photo they uploaded earlier may no longer be used.
  const viewer = await getViewer();
  if (viewer) await removeUnusedUploads(supabase, viewer.id).catch(() => undefined);
  revalidatePath("/", "layout");
  redirect(safeNextPath(formData.get("back")?.toString(), `/books/${bookId}`));
}

const clubSchema = z.object({
  bookId: z.uuid(),
  clubBookId: z.uuid(),
  coverUrl: z.union([z.literal(""), z.string().regex(OPEN_LIBRARY_COVER)]),
});

/** A club's cover art for its book (owner and admins; empty follows the owner's art again). */
export async function chooseClubCoverAction(formData: FormData) {
  const parsed = clubSchema.safeParse({
    bookId: formData.get("bookId"),
    clubBookId: formData.get("clubBookId"),
    coverUrl: formData.get("coverUrl") ?? "",
  });
  if (!parsed.success) redirect("/clubs");
  const { bookId, clubBookId, coverUrl } = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_club_book_cover", { p_club_book: clubBookId, p_cover_url: coverUrl || null });
  if (error) redirect(`/books/${bookId}/cover?clubBook=${clubBookId}&error=1`);
  const { data } = await supabase.from("club_books").select("club_id").eq("id", clubBookId).maybeSingle();
  revalidatePath("/", "layout");
  redirect(safeNextPath(formData.get("back")?.toString(), data ? `/clubs/${data.club_id}/books/${clubBookId}` : `/books/${bookId}`));
}

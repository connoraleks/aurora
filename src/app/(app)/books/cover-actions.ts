"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { OPEN_LIBRARY_COVER } from "@/domain/covers";
import { createClient } from "@/lib/supabase/server";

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
  revalidatePath("/", "layout");
  redirect(`/books/${bookId}`);
}

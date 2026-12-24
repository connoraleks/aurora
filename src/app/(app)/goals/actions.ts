"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface FinishState {
  error?: string;
  ok?: boolean;
}

const schema = z.object({
  shelfId: z.uuid(),
  bookId: z.uuid(),
  finishBy: z.iso.date("Pick a day."),
  remind: z.boolean(),
});

/** Set or change the day to finish a book by, or (with `remove`) take it away. */
export async function setFinishByAction(_prev: FinishState, form: FormData): Promise<FinishState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to set a date." };
  const remove = form.get("remove") === "yes";
  const parsed = schema.safeParse({
    shelfId: form.get("shelfId"),
    bookId: form.get("bookId"),
    finishBy: remove ? "2000-01-01" : form.get("finishBy"),
    remind: form.get("remind") === "on",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Pick a day." };
  const { shelfId, bookId, finishBy, remind } = parsed.data;

  const supabase = await createClient();
  const { error } = remove
    ? await supabase.from("finish_goals").delete().eq("user_book_id", shelfId)
    : await supabase.from("finish_goals").upsert({ user_book_id: shelfId, finish_by: finishBy, remind }, { onConflict: "user_book_id" });
  if (error) return { error: remove ? "Couldn't remove the date. Try again." : "Couldn't save the date. Try again." };

  revalidatePath("/goals");
  revalidatePath(`/books/${bookId}`);
  return { ok: true };
}

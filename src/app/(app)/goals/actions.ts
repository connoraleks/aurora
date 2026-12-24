"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { targetProblem } from "@/domain/pace-goal";
import { validateShelfName } from "@/domain/bookcase";
import { getMyCollections } from "@/lib/data";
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

const shelfGoalSchema = z.object({
  /** None: make a new shelf called `name`. */
  shelfId: z.uuid().nullable(),
  name: z.string(),
  /** What goes on the shelf (shelf entry ids); null leaves its books as they are. */
  books: z.array(z.uuid()).min(1, "Pick at least one book.").max(500, "That's a lot of books. Pick 500 or fewer.").nullable(),
  finishBy: z.iso.date("Pick a day.").nullable(),
});

/** Set or change a goal to read the books on a shelf, making the shelf if it's new. */
export async function saveShelfGoalAction(input: z.infer<typeof shelfGoalSchema>): Promise<FinishState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to set a goal." };
  const parsed = shelfGoalSchema.safeParse(input);
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Pick at least one book." };
  const { shelfId, books, finishBy } = parsed.data;
  const named = shelfId ? { name: null } : validateShelfName(parsed.data.name, (await getMyCollections()).map((c) => c.name));
  if ("error" in named) return { error: named.error };

  const supabase = await createClient();
  const { error } = await supabase.rpc("save_shelf_goal", { p_shelf: shelfId, p_name: named.name, p_books: books, p_finish_by: finishBy });
  if (error) return { error: error.message.includes("up to 100") ? "You can have up to 100 shelves." : "Couldn't save the goal. Try again." };
  revalidatePath("/goals");
  revalidatePath("/shelf");
  return { ok: true };
}

/** Take the goal away. The shelf and its books stay. */
export async function removeShelfGoalAction(shelfId: string): Promise<FinishState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your goals." };
  const supabase = await createClient();
  const { error } = await supabase.from("shelf_goals").delete().eq("collection_id", z.uuid().parse(shelfId));
  if (error) return { error: "Couldn't remove the goal. Try again." };
  revalidatePath("/goals");
  return { ok: true };
}

const paceSchema = z.object({
  unit: z.enum(["pages", "minutes"]),
  /** What an average day is now: where the goal starts. */
  from: z.number().int().min(0),
  target: z.number(),
  endsOn: z.iso.date("Pick a day."),
});

/** Set or change the goal to read a little more a day. One at a time. */
export async function savePaceGoalAction(input: z.infer<typeof paceSchema>): Promise<FinishState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to set a goal." };
  const parsed = paceSchema.safeParse(input);
  if (!parsed.success) return { error: parsed.error.issues[0]?.path[0] === "endsOn" ? "Pick a day." : "Pick a number." };
  const { unit, from, target, endsOn } = parsed.data;
  const problem = targetProblem(target, from, unit);
  if (problem) return { error: problem };
  const supabase = await createClient();
  const { error } = await supabase
    .from("pace_goals")
    .upsert({ user_id: viewer.id, unit, from_amount: from, target, ends_on: endsOn }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't save the goal. Try again." };
  revalidatePath("/goals");
  return { ok: true };
}

export async function removePaceGoalAction(): Promise<FinishState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your goals." };
  const supabase = await createClient();
  const { error } = await supabase.from("pace_goals").delete().eq("user_id", viewer.id);
  if (error) return { error: "Couldn't remove the goal. Try again." };
  revalidatePath("/goals");
  return { ok: true };
}

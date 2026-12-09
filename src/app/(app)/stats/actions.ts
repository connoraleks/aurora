"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface GoalState {
  error?: string;
  ok?: boolean;
}

const goalSchema = z.object({
  year: z.coerce.number().int().min(2000).max(2100),
  books: z.union([
    z.literal(""),
    z.coerce.number().int().min(1, "Aim for at least one book.").max(1000, "That's a lot of books. Try under 1,000."),
  ]),
});

/** Set, change or (with an empty target) clear the reader's goal for a year. */
export async function setGoalAction(_prev: GoalState, form: FormData): Promise<GoalState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to set a goal." };
  const parsed = goalSchema.safeParse({ year: form.get("year"), books: form.get("books") ?? "" });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Enter a number of books." };

  const supabase = await createClient();
  const { year, books } = parsed.data;
  const { error } =
    books === ""
      ? await supabase.from("reading_goals").delete().eq("user_id", viewer.id).eq("year", year)
      : await supabase
          .from("reading_goals")
          .upsert({ user_id: viewer.id, year, books }, { onConflict: "user_id,year" });
  if (error) return { error: "Couldn't save your goal. Try again." };

  revalidatePath("/home");
  revalidatePath("/stats");
  return { ok: true };
}

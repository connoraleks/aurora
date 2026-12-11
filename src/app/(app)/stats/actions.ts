"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { DAILY_GOAL_MAX, DAILY_GOAL_MIN } from "@/domain/rings";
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

const dailyGoalSchema = z.coerce
  .number()
  .int("Use a whole number of pages.")
  .min(DAILY_GOAL_MIN, "Aim for at least a page a day.")
  .max(DAILY_GOAL_MAX, `Keep it under ${DAILY_GOAL_MAX} pages a day.`);

/** Change the daily target the Today ring fills toward. */
export async function setDailyGoalAction(_prev: GoalState, form: FormData): Promise<GoalState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your daily goal." };
  const parsed = dailyGoalSchema.safeParse(form.get("pages"));
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Enter a number of pages." };

  const supabase = await createClient();
  const { error } = await supabase
    .from("user_settings")
    .upsert({ user_id: viewer.id, daily_goal_pages: parsed.data }, { onConflict: "user_id" });
  if (error) return { error: "Couldn't save your daily goal. Try again." };

  revalidatePath("/home");
  revalidatePath("/stats");
  return { ok: true };
}

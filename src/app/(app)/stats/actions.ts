"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { DAILY_GOAL_MAX, DAILY_GOAL_MIN, DAILY_MINUTES_MAX, DAILY_MINUTES_MIN, WEEK_DAYS_MAX, WEEK_DAYS_MIN } from "@/domain/rings";
import { GOAL_LIMITS, type GoalUnit } from "@/domain/stats";
import { fixError } from "@/domain/streak-fix";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export interface GoalState {
  error?: string;
  ok?: boolean;
}

const goalSchema = z.object({
  year: z.coerce.number().int().min(2000).max(2100),
  unit: z.enum(["books", "pages", "hours"]).default("books"),
  target: z.union([z.literal(""), z.coerce.number().int("Use a whole number.")]),
});

const AT_LEAST: Record<GoalUnit, string> = {
  books: "Aim for at least one book.",
  pages: "Aim for at least one page.",
  hours: "Aim for at least one hour.",
};
const TOO_MANY: Record<GoalUnit, string> = {
  books: "That's a lot of books. Try under 1,000.",
  pages: "That's a lot of pages. Try 500,000 or fewer.",
  hours: "That's a lot of hours. Try 5,000 or fewer.",
};

/** Set, change or (with an empty target) clear the reader's goal for a year, in books, pages or hours. */
export async function setGoalAction(_prev: GoalState, form: FormData): Promise<GoalState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to set a goal." };
  const parsed = goalSchema.safeParse({
    year: form.get("year"),
    unit: form.get("unit") ?? undefined,
    // Forms from before goals had units call the field "books".
    target: form.get("target") ?? form.get("books") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Enter a number." };
  const { year, unit, target } = parsed.data;
  if (target !== "" && target < 1) return { error: AT_LEAST[unit] };
  if (target !== "" && target > GOAL_LIMITS[unit].max) return { error: TOO_MANY[unit] };

  const supabase = await createClient();
  let { error } = await supabase.rpc("set_reading_goal", { p_year: year, p_unit: unit, p_target: target === "" ? null : target });
  if (error && isMissingFunction(error) && (unit === "books" || target === "")) {
    // Before the own-goals migration is deployed: the books goal, written as it used to be.
    ({ error } =
      target === ""
        ? await supabase.from("reading_goals").delete().eq("user_id", viewer.id).eq("year", year)
        : await supabase.from("reading_goals").upsert({ user_id: viewer.id, year, books: target }, { onConflict: "user_id,year" }));
  }
  if (error) return { error: "Couldn't save your goal. Try again." };

  revalidatePath("/home");
  revalidatePath("/stats");
  revalidatePath("/goals");
  return { ok: true };
}

/** PostgREST's "no such column" (the migration that adds it isn't deployed yet). */
function isMissingColumn(error: { code?: string }) {
  return error.code === "PGRST204" || error.code === "42703";
}

/** PostgREST's "no such function" (the migration that adds it isn't deployed yet). */
function isMissingFunction(error: { code?: string }) {
  return error.code === "PGRST202" || error.code === "42883";
}

const dailyGoalSchema = z.coerce
  .number()
  .int("Use a whole number of pages.")
  .min(DAILY_GOAL_MIN, "Aim for at least a page a day.")
  .max(DAILY_GOAL_MAX, `Keep it under ${DAILY_GOAL_MAX} pages a day.`);
const dailyMinutesSchema = z.coerce
  .number()
  .int("Use a whole number of minutes.")
  .min(DAILY_MINUTES_MIN, "Aim for at least a minute a day.")
  .max(DAILY_MINUTES_MAX, "A day only has 1,440 minutes.");
const weekDaysSchema = z.coerce
  .number()
  .int("Pick a number of days from 1 to 7.")
  .min(WEEK_DAYS_MIN, "Pick a number of days from 1 to 7.")
  .max(WEEK_DAYS_MAX, "Pick a number of days from 1 to 7.");

/**
 * Change what the rings fill toward: pages a day (or, when sent, minutes a day and which of the
 * two the Today ring counts), and (when sent) reading days a week.
 */
export async function setDailyGoalAction(_prev: GoalState, form: FormData): Promise<GoalState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to change your daily goal." };
  const unit = form.get("unit") === "minutes" ? "minutes" : form.get("unit") === "pages" ? "pages" : null;
  const parsed = dailyGoalSchema.safeParse(form.get("pages"));
  if (!parsed.success && unit !== "minutes") return { error: parsed.error.issues[0]?.message ?? "Enter a number of pages." };
  const minutes = form.get("minutes") === null ? null : dailyMinutesSchema.safeParse(form.get("minutes"));
  if (minutes && !minutes.success && unit === "minutes") return { error: minutes.error.issues[0]?.message ?? "Enter a number of minutes." };
  const days = form.get("days") === null ? null : weekDaysSchema.safeParse(form.get("days"));
  if (days && !days.success) return { error: days.error.issues[0]?.message ?? "Pick a number of days from 1 to 7." };

  const supabase = await createClient();
  const save = (values: Record<string, number | string>) =>
    supabase.from("user_settings").upsert({ user_id: viewer.id, ...values }, { onConflict: "user_id" });
  const values: Record<string, number | string> = {
    ...(parsed.success ? { daily_goal_pages: parsed.data } : {}),
    ...(days ? { week_days_goal: days.data } : {}),
    ...(unit ? { daily_goal_unit: unit } : {}),
    ...(unit && minutes?.success ? { daily_goal_minutes: minutes.data } : {}),
  };
  let { error } = await save(values);
  if (error && unit && isMissingColumn(error)) {
    // Before the timer migration is deployed there is no minutes goal.
    if (unit === "minutes") return { error: "Minutes goals aren't ready yet. Try again in a few minutes." };
    delete values.daily_goal_unit;
    delete values.daily_goal_minutes;
    ({ error } = await save(values));
  }
  // Before the own-goals migration is deployed there is no week column: save the pages alone.
  if (error && days && parsed.success && isMissingColumn(error)) ({ error } = await save({ daily_goal_pages: parsed.data }));
  if (error) return { error: "Couldn't save your daily goal. Try again." };

  revalidatePath("/home");
  revalidatePath("/stats");
  revalidatePath("/goals");
  return { ok: true };
}

export interface FixState {
  error?: string;
}

/** Mark a missed day from the past week as read (on), or take a fixed day back (off). */
export async function fixStreakDayAction(_prev: FixState, form: FormData): Promise<FixState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to fix a day." };
  const parsed = z.object({ day: z.iso.date(), mode: z.enum(["on", "off"]) }).safeParse({ day: form.get("day"), mode: form.get("mode") });
  if (!parsed.success) return { error: "Pick a day from the past week." };
  const supabase = await createClient();
  const { error } =
    parsed.data.mode === "on"
      ? await supabase.rpc("fix_streak_day", { p_day: parsed.data.day, p_tz: await getViewerTimeZone() })
      : await supabase.rpc("unfix_streak_day", { p_day: parsed.data.day });
  if (error) return { error: fixError(`${error.message} ${error.hint ?? ""}`) };
  revalidatePath("/stats");
  revalidatePath("/home");
  return {};
}

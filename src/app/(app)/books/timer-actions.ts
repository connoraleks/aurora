"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient, getViewer } from "@/lib/supabase/server";

export type TimerState = { error?: string };

function refresh() {
  // The bar sits in the layout of every page.
  revalidatePath("/", "layout");
}

/** Starts timing a book in your library (replacing a timer that's already running). */
export async function startTimerAction(shelfId: string): Promise<TimerState> {
  const parsed = z.uuid().safeParse(shelfId);
  if (!parsed.success) return { error: "Couldn't start the timer." };
  if (!(await getViewer())) return { error: "Sign in again to start the timer." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("start_reading_timer", { p_user_book: parsed.data });
  if (error) return { error: "Couldn't start the timer. Try again." };
  refresh();
  return {};
}

export async function pauseTimerAction(): Promise<TimerState> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("pause_reading_timer");
  if (error) return { error: "Couldn't pause the timer." };
  refresh();
  return {};
}

export async function resumeTimerAction(): Promise<TimerState> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("resume_reading_timer");
  if (error) return { error: "Couldn't start the timer again." };
  refresh();
  return {};
}

/** Throws the timer away without logging anything. */
export async function discardTimerAction(): Promise<TimerState> {
  const viewer = await getViewer();
  if (!viewer) return {};
  const supabase = await createClient();
  const { error } = await supabase.from("reading_timers").delete().eq("user_id", viewer.id);
  if (error) return { error: "Couldn't discard the timer." };
  refresh();
  return {};
}

import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { historyMonth, lastDayOf, monthToShow, type HistoryMonth, type LogRow } from "@/domain/history";
import { dayKey } from "@/domain/stats";
import { loadFixedDays } from "@/lib/stats";

/**
 * A month of the reader's reading history: the month asked for (YYYY-MM, or a day in it), or
 * this month. Takes the Supabase client so the website (cookie session) and /api/v1 (bearer
 * token) share it; the database lists only the reader's own entries.
 */
export async function loadHistoryMonth(
  supabase: SupabaseClient,
  userId: string,
  timeZone: string,
  asked: unknown,
  now: Date = new Date(),
): Promise<HistoryMonth> {
  const today = dayKey(now, timeZone);
  const month = monthToShow(asked, today);
  // One round trip: the month's entries, the days marked as read, and the reader's first entry
  // (there is nothing to page back to before its month).
  const [log, fixedDays, first] = await Promise.all([
    supabase.rpc("reading_log", { p_tz: timeZone, p_from: `${month}-01`, p_to: lastDayOf(month) }),
    loadFixedDays(supabase, userId),
    supabase
      .from("progress_events")
      .select("created_at")
      .eq("user_id", userId)
      .not("source", "in", "(goodreads,storygraph,hardcover)")
      .order("created_at")
      .limit(1),
  ]);
  if (first.error) throw first.error;
  const firstAt = (first.data?.[0] as { created_at: string } | undefined)?.created_at;
  const firstDay = firstAt ? dayKey(firstAt, timeZone) : null;
  if (log.error) throw log.error;
  return historyMonth((log.data ?? []) as LogRow[], { month, today, fixedDays, firstDay });
}

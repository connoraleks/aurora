import "server-only";

import { dailyAverage, type DailyAverage, type FinishGoal } from "@/domain/finish-by";
import { dayKey } from "@/domain/stats";
import { loadDayMap } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

/**
 * The reader's own day to finish one book by, for its page. The Goals page and the iPhone app
 * get every book's with the reading stats (loadReadingStats). Null while there is none, or the
 * migration isn't deployed yet.
 */
export async function getMyFinishGoal(bookId: string): Promise<Pick<FinishGoal, "finishBy" | "remind"> | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data } = await supabase
    .from("finish_goals")
    .select("finish_by, remind, entry:user_books!inner(book_id)")
    .eq("user_id", viewer.id)
    .eq("entry.book_id", bookId)
    .maybeSingle<{ finish_by: string; remind: boolean }>();
  return data ? { finishBy: data.finish_by, remind: data.remind } : null;
}

/** What the reader gets through on an average day lately (the same number the Goals page uses). */
export async function getMyDailyAverage(): Promise<DailyAverage> {
  const viewer = await getViewer();
  if (!viewer) return { pages: 0, minutes: 0 };
  const [supabase, timeZone] = await Promise.all([createClient(), getViewerTimeZone()]);
  return dailyAverage(await loadDayMap(supabase, viewer.id, timeZone), dayKey(new Date(), timeZone));
}

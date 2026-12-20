import "server-only";

import { cache } from "react";
import { timerFromRow, type ReadingTimer, type TimerRow } from "@/domain/reading-timer";
import { createClient, getViewer } from "@/lib/supabase/server";

/** The reader's running (or paused) timer with the book it's timing, for the bar on every page. */
export interface MyReadingTimer extends ReadingTimer {
  bookId: string;
  title: string;
  format: string | null;
}

/**
 * The signed-in reader's timer, or null. RLS limits the row to the reader. Null too while the
 * timer migration isn't deployed (no table), so no page breaks.
 */
export const getMyReadingTimer = cache(async (): Promise<MyReadingTimer | null> => {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("reading_timers")
    .select("user_book_id, started_at, paused_at, paused_seconds, user_book:user_books!inner(book_id, format, book:books!inner(title))")
    .eq("user_id", viewer.id)
    .maybeSingle();
  if (error || !data) return null;
  const row = data as unknown as TimerRow & { user_book: { book_id: string; format: string | null; book: { title: string } } };
  const timer = timerFromRow(row);
  if (!timer) return null;
  return { ...timer, bookId: row.user_book.book_id, title: row.user_book.book.title, format: row.user_book.format };
});

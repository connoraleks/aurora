import { cache } from "react";
import type { BookSpeed, FinishTime, QuickRead } from "@/domain/finish-times";
import { createClient } from "@/lib/supabase/server";

/**
 * Finish times and reading speed, as the database works them out. Who may be ranked and what is
 * private is decided there; a speed is only ever its own reader's.
 */

const numberOrNull = (v: unknown) => (v == null ? null : Number(v));

function finishTimes(rows: unknown): FinishTime[] {
  return ((rows ?? []) as FinishTime[]).map((r) => ({ ...r, day: r.day ?? null, progress_percent: numberOrNull(r.progress_percent) }));
}

/** You, your friends and your club mates on this book: finished first, by days, then still reading. */
export const getFinishTimes = cache(async (bookId: string): Promise<FinishTime[]> => {
  const { data } = await (await createClient()).rpc("finish_times", { p_book: bookId });
  return finishTimes(data);
});

/** A club's finish times for one of its books; empty until the club has met about it. */
export const getClubFinishTimes = cache(async (clubBookId: string): Promise<FinishTime[]> => {
  const { data } = await (await createClient()).rpc("club_finish_times", { p_club_book: clubBookId });
  return finishTimes(data);
});

/** Your pages an hour for each book, latest first, or for one book. */
export const getMyReadingSpeeds = cache(async (bookId: string | null = null): Promise<BookSpeed[]> => {
  const { data } = await (await createClient()).rpc("my_reading_speeds", { p_book: bookId });
  return ((data ?? []) as BookSpeed[]).map((r) => ({ ...r, pages: Number(r.pages), speed: numberOrNull(r.speed) }));
});

/** Your quickest finished books, by pages a day. */
export const getMyQuickestReads = cache(async (): Promise<QuickRead[]> => {
  const { data } = await (await createClient()).rpc("my_quickest_reads", {});
  return (data ?? []) as QuickRead[];
});

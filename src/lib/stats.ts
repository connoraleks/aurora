import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import {
  addDays,
  dailyActivity,
  dayKey,
  estimateFinish,
  goalPace,
  heatmap,
  streaks,
  totalsBetween,
  weekday,
  yearSummary,
  type DayActivity,
  type FinishEstimate,
  type GoalPace,
  type HeatmapCell,
  type PeriodTotals,
  type ShelfStat,
  type StatCopy,
  type StatEvent,
  type Streaks,
  type YearSummary,
} from "@/domain/stats";
import { DEFAULT_DAILY_GOAL, dailyRings, type Ring } from "@/domain/rings";

export interface ReadingStats {
  timeZone: string;
  today: string;
  streaks: Streaks;
  thisWeek: PeriodTotals;
  /** The last 7 days, oldest first, for a small bar chart. */
  lastSevenDays: DayActivity[];
  year: YearSummary;
  heatmap: HeatmapCell[][];
  /** Totals since the first logged entry. */
  allTime: PeriodTotals & { booksFinished: number };
  hasActivity: boolean;
  /** This year's goal, if the reader set one. */
  goal: GoalPace | null;
  /** Time left and finish estimate for each book being read, by shelf entry id. */
  estimates: Record<string, FinishEstimate>;
  /** Daily target in pages (listening minutes count as pages). */
  dailyGoal: number;
  /** Today, this week and streak rings. */
  rings: Ring[];
}

// Plenty for years of daily logging; the query is the reader's own rows only.
const MAX_EVENTS = 20_000;
// Supabase's Data API returns at most 1,000 rows per request (max_rows), whatever
// .limit() asks for, so events are read in pages.
const PAGE_SIZE = 1_000;

/** The reader's progress events, oldest first. Newest are read first, so a cap drops the oldest. */
async function loadEvents(supabase: SupabaseClient, userId: string) {
  type Row = { user_book_id: string; format: string; percent: number | string; source: string; created_at: string };
  const rows: Row[] = [];
  for (let from = 0; from < MAX_EVENTS; from += PAGE_SIZE) {
    const { data, error } = await supabase
      .from("progress_events")
      .select("user_book_id, format, percent, source, created_at")
      .eq("user_id", userId)
      .order("created_at", { ascending: false })
      .order("id", { ascending: false })
      .range(from, from + PAGE_SIZE - 1);
    if (error) throw error;
    rows.push(...((data ?? []) as Row[]));
    if (!data || data.length < PAGE_SIZE) break;
  }
  return rows.reverse();
}

/**
 * Everything the stats page shows, for one reader. Takes the Supabase client so the web
 * app (cookie session) and /api/v1 (bearer token) share it; RLS limits rows to the reader.
 */
export async function loadReadingStats(
  supabase: SupabaseClient,
  userId: string,
  timeZone: string,
  now: Date = new Date(),
): Promise<ReadingStats> {
  const year = Number(dayKey(now, timeZone).slice(0, 4));
  const [shelfRes, eventsRes, goalRes, settingsRes] = await Promise.all([
    supabase
      .from("user_books")
      .select(
        "id, status, format, total_pages, total_seconds, progress_percent, started_on, finished_on, book:books!inner(page_count)",
      )
      .eq("user_id", userId),
    loadEvents(supabase, userId),
    supabase.from("reading_goals").select("books").eq("user_id", userId).eq("year", year).maybeSingle(),
    supabase.from("user_settings").select("daily_goal_pages").eq("user_id", userId).maybeSingle(),
  ]);
  const dailyGoal = (settingsRes.data as { daily_goal_pages: number } | null)?.daily_goal_pages ?? DEFAULT_DAILY_GOAL;
  if (shelfRes.error) throw shelfRes.error;

  type ShelfRow = {
    id: string;
    status: ShelfStat["status"];
    format: ShelfStat["format"];
    total_pages: number | null;
    total_seconds: number | null;
    progress_percent: number | string;
    started_on: string | null;
    finished_on: string | null;
    book: { page_count: number | null };
  };
  const shelf = (shelfRes.data ?? []) as unknown as ShelfRow[];

  const copies = new Map<string, StatCopy>();
  const shelfStats: ShelfStat[] = [];
  for (const row of shelf) {
    const pages = row.total_pages ?? row.book?.page_count ?? null;
    copies.set(row.id, { pages, seconds: row.total_seconds });
    shelfStats.push({
      status: row.status,
      format: row.format,
      finishedOn: row.finished_on,
      pages,
      seconds: row.total_seconds,
    });
  }

  const events: StatEvent[] = eventsRes.map((e) => ({
    userBookId: e.user_book_id,
    format: e.format as StatEvent["format"],
    percent: Number(e.percent),
    source: e.source as StatEvent["source"],
    createdAt: e.created_at,
  }));

  const days = dailyActivity(events, copies, timeZone);
  const today = dayKey(now, timeZone);
  const monday = addDays(today, -weekday(today));
  const yearStats = yearSummary(shelfStats, days, year);
  const target = (goalRes.data as { books: number } | null)?.books;

  const streakInfo = streaks(days.keys(), today);
  const lastSevenDays = Array.from({ length: 7 }, (_, i) => {
    const date = addDays(today, i - 6);
    return days.get(date) ?? { date, pages: 0, seconds: 0, percent: 0 };
  });

  return {
    timeZone,
    today,
    streaks: streakInfo,
    thisWeek: totalsBetween(days, monday, today),
    lastSevenDays,
    dailyGoal,
    rings: dailyRings(lastSevenDays, today, streakInfo, dailyGoal),
    year: yearStats,
    heatmap: heatmap(days, today),
    allTime: {
      ...totalsBetween(days, "0000-01-01", "9999-12-31"),
      booksFinished: shelfStats.filter((s) => s.status === "finished").length,
    },
    hasActivity: days.size > 0,
    goal: target ? goalPace(target, yearStats.booksFinished, today) : null,
    estimates: Object.fromEntries(
      shelf
        .filter((row) => row.status === "reading")
        .map((row) => {
          const copy = copies.get(row.id)!;
          const bookEvents = events.filter((e) => e.userBookId === row.id);
          const current = {
            percent: Number(row.progress_percent),
            format: row.format,
            pages: copy.pages,
            seconds: copy.seconds,
            startedOn: row.started_on,
          };
          return [row.id, estimateFinish(bookEvents, current, today, timeZone)];
        }),
    ),
  };
}

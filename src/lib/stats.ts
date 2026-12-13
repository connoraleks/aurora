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
  allTime: PeriodTotals & { booksFinished: number; issuesFinished: number };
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

type EventRow = { user_book_id: string; format: string; percent: number | string; source: string; created_at: string };

/** Progress events, oldest first. Newest are read first, so a cap drops the oldest. */
async function loadEvents(supabase: SupabaseClient, userId: string, userBookIds?: string[]) {
  const rows: EventRow[] = [];
  if (userBookIds && userBookIds.length === 0) return rows;
  for (let from = 0; from < MAX_EVENTS; from += PAGE_SIZE) {
    let query = supabase
      .from("progress_events")
      .select("user_book_id, format, percent, source, created_at")
      .eq("user_id", userId);
    if (userBookIds) query = query.in("user_book_id", userBookIds);
    const { data, error } = await query
      .order("created_at", { ascending: false })
      .order("id", { ascending: false })
      .range(from, from + PAGE_SIZE - 1);
    if (error) throw error;
    rows.push(...((data ?? []) as EventRow[]));
    if (!data || data.length < PAGE_SIZE) break;
  }
  return rows.reverse();
}

function toStatEvents(rows: EventRow[]): StatEvent[] {
  return rows.map((e) => ({
    userBookId: e.user_book_id,
    format: e.format as StatEvent["format"],
    percent: Number(e.percent),
    source: e.source as StatEvent["source"],
    createdAt: e.created_at,
  }));
}

/**
 * What was read each day, added up by the database (reading_days), so this reads one row
 * per active day instead of every event ever logged. Falls back to adding up the events
 * here if the function isn't deployed yet or doesn't know the time zone.
 */
async function loadDays(
  supabase: SupabaseClient,
  userId: string,
  timeZone: string,
  copies: ReadonlyMap<string, StatCopy>,
): Promise<Map<string, DayActivity>> {
  const { data, error } = await supabase.rpc("reading_days", { p_tz: timeZone });
  if (!error && Array.isArray(data)) {
    const rows = data as { day: string; pages: number; seconds: number; percent: number }[];
    return new Map(
      rows.map((r) => [r.day, { date: r.day, pages: r.pages, seconds: r.seconds, percent: Number(r.percent) }]),
    );
  }
  return dailyActivity(toStatEvents(await loadEvents(supabase, userId)), copies, timeZone);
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
  const [shelfRes, goalRes, settingsRes] = await Promise.all([
    supabase
      .from("user_books")
      .select(
        "id, book_id, status, format, total_pages, total_seconds, progress_percent, started_on, finished_on, book:books!inner(page_count)",
      )
      .eq("user_id", userId),
    supabase.from("reading_goals").select("books").eq("user_id", userId).eq("year", year).maybeSingle(),
    supabase.from("user_settings").select("daily_goal_pages").eq("user_id", userId).maybeSingle(),
  ]);
  const dailyGoal = (settingsRes.data as { daily_goal_pages: number } | null)?.daily_goal_pages ?? DEFAULT_DAILY_GOAL;
  if (shelfRes.error) throw shelfRes.error;

  type ShelfRow = {
    id: string;
    book_id: string;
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
  const issues = await issueBookIds(supabase, shelf.map((row) => row.book_id));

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
      isIssue: issues.has(row.book_id),
    });
  }

  // Daily totals, and the events of the books being read (for their finish estimates).
  const readingIds = shelf.filter((row) => row.status === "reading").map((row) => row.id);
  const [days, readingEvents] = await Promise.all([
    loadDays(supabase, userId, timeZone, copies),
    loadEvents(supabase, userId, readingIds).then(toStatEvents),
  ]);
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
      booksFinished: shelfStats.filter((s) => s.status === "finished" && !s.isIssue).length,
      issuesFinished: shelfStats.filter((s) => s.status === "finished" && s.isIssue).length,
    },
    hasActivity: days.size > 0,
    goal: target ? goalPace(target, yearStats.booksFinished, today) : null,
    estimates: Object.fromEntries(
      shelf
        .filter((row) => row.status === "reading")
        .map((row) => {
          const copy = copies.get(row.id)!;
          const bookEvents = readingEvents.filter((e) => e.userBookId === row.id);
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

/**
 * Which of these books are single comic issues. Its own query, so stats still load (counting
 * everything as books) before the comics migration has run.
 */
async function issueBookIds(supabase: SupabaseClient, bookIds: string[]): Promise<Set<string>> {
  const out = new Set<string>();
  for (let i = 0; i < bookIds.length; i += 300) {
    const { data, error } = await supabase.from("books").select("id").eq("comic_kind", "issue").in("id", bookIds.slice(i, i + 300));
    if (error) return out;
    for (const row of (data ?? []) as { id: string }[]) out.add(row.id);
  }
  return out;
}

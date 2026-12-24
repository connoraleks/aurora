import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import {
  addDays,
  dailyActivity,
  dayKey,
  estimateFinish,
  goalPace,
  heatmap,
  isGoalUnit,
  streaks,
  totalsBetween,
  upcomingGoalYear,
  weekday,
  yearGoal,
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
  type UpcomingGoal,
  type YearGoal,
  type YearSummary,
} from "@/domain/stats";
import { dailyAverage, mergeFinishGoals, type DailyAverage, type FinishGoal } from "@/domain/finish-by";
import { weekAverages, type PaceGoal, type WeekAverage } from "@/domain/pace-goal";
import type { ShelfGoal } from "@/domain/shelf-goals";
import { streakFix, type StreakFix } from "@/domain/streak-fix";
import {
  DEFAULT_DAILY_GOAL,
  DEFAULT_DAILY_MINUTES,
  DEFAULT_WEEK_DAYS_GOAL,
  dailyRings,
  isDailyGoalUnit,
  type DailyGoalUnit,
  type Ring,
} from "@/domain/rings";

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
  /** This year's goal in books, pages or hours, if the reader set one. */
  yearGoal: YearGoal | null;
  /**
   * The same goal when it counts books, else null: iPhone apps from before goals had units
   * read this field and call everything in it books.
   */
  goal: GoalPace | null;
  /** In December, next year and the goal set for it so far (so it can be set ahead). Otherwise null. */
  upcomingGoal: UpcomingGoal | null;
  /** Books with a day to finish them by, soonest first: the reader's own dates and their clubs'. */
  finishGoals: FinishGoal[];
  /** Shelves whose books the reader wants to read, in the order the goals were set. */
  shelfGoals: ShelfGoal[];
  /** The goal to read a little more a day, when there is one. */
  paceGoal: PaceGoal | null;
  /** An average day of each of the last four weeks, oldest first. */
  weekAverages: WeekAverage[];
  /** Pages and minutes on an average day lately, for whether a goal fits. */
  dailyAverage: DailyAverage;
  /** Time left and finish estimate for each book being read, by shelf entry id. */
  estimates: Record<string, FinishEstimate>;
  /** Daily target in pages (listening counts as the pages heard). Older iPhone apps edit this one. */
  dailyGoal: number;
  /** What the Today ring counts: pages (dailyGoal) or minutes (dailyGoalMinutes). */
  dailyGoalUnit: DailyGoalUnit;
  /** Daily target in minutes read and listened, used when dailyGoalUnit is "minutes". */
  dailyGoalMinutes: number;
  /** Reading days a week that close the week ring (1 to 7). */
  weekDaysGoal: number;
  /** Today, this week and streak rings. */
  rings: Ring[];
  /** Days marked as read after the fact (YYYY-MM-DD): they keep the streak going, nothing else. */
  fixedDays: string[];
  /** The past week, read, fixed or missed, and how many fixes are left. */
  streakFix: StreakFix;
}

/**
 * The reader's goal for a year with how far along it is, in its own unit. Before the
 * own-goals migration is deployed the function doesn't exist: a books goal is read as before.
 */
export async function loadYearGoal(
  supabase: SupabaseClient,
  userId: string,
  year: number,
  timeZone: string,
  booksFinished: () => number | PromiseLike<number>,
): Promise<{ unit: YearGoal["unit"]; target: number; done: number } | null> {
  const res = await supabase
    .rpc("reader_goal", { p_user: userId, p_year: year, p_tz: timeZone })
    .maybeSingle<{ unit: string; target: number; done: number }>();
  if (!res.error) {
    const row = res.data;
    return row && isGoalUnit(row.unit) ? { unit: row.unit, target: Number(row.target), done: Number(row.done) } : null;
  }
  const old = await supabase.from("reading_goals").select("books").eq("user_id", userId).eq("year", year).maybeSingle();
  const books = (old.data as { books: number } | null)?.books;
  return books ? { unit: "books", target: books, done: await booksFinished() } : null;
}

// Plenty for years of daily logging; the query is the reader's own rows only.
const MAX_EVENTS = 20_000;
// Supabase's Data API returns at most 1,000 rows per request (max_rows), whatever
// .limit() asks for, so events are read in pages.
const PAGE_SIZE = 1_000;

export type EventRow = { user_book_id: string; format: string; percent: number | string; source: string; created_at: string; minutes?: number | null };

/**
 * Progress events, oldest first. Newest are read first, so a cap drops the oldest. With
 * `onlyReading`, just the events of the books being read now: the filter rides on the join
 * to the shelf row, so it needs no list of ids (and no earlier query to get one).
 */
export async function loadEvents(supabase: SupabaseClient, userId: string, onlyReading = false) {
  const rows: EventRow[] = [];
  for (let from = 0; from < MAX_EVENTS; from += PAGE_SIZE) {
    const columns = "user_book_id, format, percent, source, created_at, minutes";
    let query = supabase
      .from("progress_events")
      .select(onlyReading ? `${columns}, user_book:user_books!inner(status)` : columns)
      .eq("user_id", userId);
    if (onlyReading) query = query.eq("user_book.status", "reading");
    const { data, error } = await query
      .order("created_at", { ascending: false })
      .order("id", { ascending: false })
      .range(from, from + PAGE_SIZE - 1);
    if (error) throw error;
    rows.push(...((data ?? []) as unknown as EventRow[]));
    if (!data || data.length < PAGE_SIZE) break;
  }
  return rows.reverse();
}

export function toStatEvents(rows: EventRow[]): StatEvent[] {
  return rows.map((e) => ({
    userBookId: e.user_book_id,
    format: e.format as StatEvent["format"],
    percent: Number(e.percent),
    source: e.source as StatEvent["source"],
    createdAt: e.created_at,
    minutes: e.minutes,
  }));
}

/**
 * What was read each day, added up by the database (reading_days), so this reads one row
 * per active day instead of every event ever logged. Null if the function isn't deployed
 * yet or doesn't know the time zone; the caller then adds up the events itself.
 */
async function loadDays(supabase: SupabaseClient, timeZone: string): Promise<Map<string, DayActivity> | null> {
  const { data, error } = await supabase.rpc("reading_days", { p_tz: timeZone });
  if (error || !Array.isArray(data)) return null;
  const rows = data as { day: string; pages: number; seconds: number; listened_pages?: number; percent: number; minutes?: number }[];
  return new Map(
    rows.map((r) => [
      r.day,
      {
        date: r.day,
        pages: r.pages,
        seconds: r.seconds,
        listenedPages: r.listened_pages ?? 0,
        percent: Number(r.percent),
        // Before the timer migration: listening time is all the time there is.
        minutes: r.minutes ?? Math.round(r.seconds / 60),
      },
    ]),
  );
}

/**
 * What the reader read each day (in their time zone), for pictures and checks that need only
 * the days: the database's daily totals, or the events added up here when those aren't there.
 */
export async function loadDayMap(supabase: SupabaseClient, userId: string, timeZone: string): Promise<Map<string, DayActivity>> {
  const days = await loadDays(supabase, timeZone);
  if (days) return days;
  const [shelfRes, rows] = await Promise.all([
    supabase.from("user_books").select("id, total_pages, total_seconds, book:books!inner(page_count)").eq("user_id", userId),
    loadEvents(supabase, userId),
  ]);
  if (shelfRes.error) throw shelfRes.error;
  type Row = { id: string; total_pages: number | null; total_seconds: number | null; book: { page_count: number | null } };
  const copies = new Map<string, StatCopy>(
    ((shelfRes.data ?? []) as unknown as Row[]).map((r) => [r.id, { pages: r.total_pages ?? r.book?.page_count ?? null, seconds: r.total_seconds }]),
  );
  return dailyActivity(toStatEvents(rows), copies, timeZone);
}

/**
 * The days the reader wants to finish books by, and the dates their clubs set for the books
 * they are reading now. Extras: empty when a lookup fails or the migration isn't deployed yet.
 */
async function loadFinishDates(supabase: SupabaseClient, userId: string, today: string) {
  const [own, clubs] = await Promise.all([
    supabase.from("finish_goals").select("user_book_id, finish_by, remind").eq("user_id", userId),
    supabase.from("club_books").select("book_id, finish_by, club:clubs!inner(id, name)").eq("status", "current").gte("finish_by", today),
  ]);
  return {
    own: (own.data ?? []) as { user_book_id: string; finish_by: string; remind: boolean }[],
    clubs: (clubs.data ?? []) as unknown as { book_id: string; finish_by: string; club: { id: string; name: string } }[],
  };
}

/** The shelves the reader wants to read, with their days. Empty before the migration is deployed. */
async function loadShelfGoals(supabase: SupabaseClient, userId: string): Promise<ShelfGoal[]> {
  const { data } = await supabase.from("shelf_goals").select("collection_id, finish_by").eq("user_id", userId).order("created_at");
  return (data ?? []).map((g) => ({ shelfId: g.collection_id as string, finishBy: g.finish_by as string | null }));
}

/** The goal to read a little more a day. Null when there is none, or before the migration is deployed. */
async function loadPaceGoal(supabase: SupabaseClient, userId: string): Promise<PaceGoal | null> {
  const { data } = await supabase
    .from("pace_goals")
    .select("unit, from_amount, target, ends_on")
    .eq("user_id", userId)
    .maybeSingle<{ unit: PaceGoal["unit"]; from_amount: number; target: number; ends_on: string }>();
  return data && { unit: data.unit, from: data.from_amount, target: data.target, endsOn: data.ends_on };
}

type RingGoals = { dailyGoal: number; weekDaysGoal: number; dailyGoalUnit: DailyGoalUnit; dailyGoalMinutes: number };

/**
 * Days the reader marked as read after the fact. Empty before the streak-fix migration is
 * deployed, or if the lookup fails: the streak then counts logged days only.
 */
export async function loadFixedDays(supabase: SupabaseClient, userId: string): Promise<Set<string>> {
  try {
    const { data, error } = await supabase.from("streak_fixes").select("day").eq("user_id", userId).order("day", { ascending: false }).limit(2000);
    if (error) return new Set();
    return new Set(((data ?? []) as { day: string }[]).map((r) => r.day));
  } catch {
    return new Set();
  }
}

/** Logged days and fixed days together: what a streak counts. */
export function streakDays(days: ReadonlyMap<string, unknown>, fixed: ReadonlySet<string>): Set<string> {
  return new Set([...days.keys(), ...fixed]);
}

/**
 * The reader's daily target (pages or minutes) and reading days a week. Before the timer and
 * own-goals migrations are deployed their columns don't exist: what is there is read alone.
 */
export async function loadRingGoals(supabase: SupabaseClient, userId: string): Promise<RingGoals> {
  const base = { dailyGoalUnit: "pages" as DailyGoalUnit, dailyGoalMinutes: DEFAULT_DAILY_MINUTES };
  const res = await supabase
    .from("user_settings")
    .select("daily_goal_pages, week_days_goal, daily_goal_unit, daily_goal_minutes")
    .eq("user_id", userId)
    .maybeSingle();
  if (!res.error) {
    const row = res.data as { daily_goal_pages: number; week_days_goal: number; daily_goal_unit: string; daily_goal_minutes: number } | null;
    return {
      dailyGoal: row?.daily_goal_pages ?? DEFAULT_DAILY_GOAL,
      weekDaysGoal: row?.week_days_goal ?? DEFAULT_WEEK_DAYS_GOAL,
      dailyGoalUnit: isDailyGoalUnit(row?.daily_goal_unit) ? row.daily_goal_unit : "pages",
      dailyGoalMinutes: row?.daily_goal_minutes ?? DEFAULT_DAILY_MINUTES,
    };
  }
  const mid = await supabase.from("user_settings").select("daily_goal_pages, week_days_goal").eq("user_id", userId).maybeSingle();
  if (!mid.error) {
    const row = mid.data as { daily_goal_pages: number; week_days_goal: number } | null;
    return { ...base, dailyGoal: row?.daily_goal_pages ?? DEFAULT_DAILY_GOAL, weekDaysGoal: row?.week_days_goal ?? DEFAULT_WEEK_DAYS_GOAL };
  }
  const old = await supabase.from("user_settings").select("daily_goal_pages").eq("user_id", userId).maybeSingle();
  return {
    ...base,
    dailyGoal: (old.data as { daily_goal_pages: number } | null)?.daily_goal_pages ?? DEFAULT_DAILY_GOAL,
    weekDaysGoal: DEFAULT_WEEK_DAYS_GOAL,
  };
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
  const today = dayKey(now, timeZone);
  const year = Number(today.slice(0, 4));
  const nextYear = upcomingGoalYear(today);
  // One round trip: nothing here needs another query's answer first.
  const [shelfRes, goalRow, nextGoalRow, ringGoals, daysRes, readingEvents, fixed, finishDates, shelfGoals, paceGoal] = await Promise.all([
    supabase
      .from("user_books")
      .select(
        "id, book_id, status, format, total_pages, total_seconds, progress_percent, started_on, finished_on, book:books!inner(page_count, comic_kind)",
      )
      .eq("user_id", userId),
    // A books goal's count comes from the shelf below, so the fallback's own count isn't needed.
    loadYearGoal(supabase, userId, year, timeZone, () => 0),
    // December only: next year's goal, to show or offer. Nothing counts toward it yet.
    nextYear ? loadYearGoal(supabase, userId, nextYear, timeZone, () => 0) : null,
    loadRingGoals(supabase, userId),
    // Daily totals, and the events of the books being read (for their finish estimates).
    loadDays(supabase, timeZone),
    loadEvents(supabase, userId, true).then(toStatEvents),
    loadFixedDays(supabase, userId),
    loadFinishDates(supabase, userId, today),
    loadShelfGoals(supabase, userId),
    loadPaceGoal(supabase, userId),
  ]);
  const { dailyGoal, weekDaysGoal, dailyGoalUnit, dailyGoalMinutes } = ringGoals;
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
    book: { page_count: number | null; comic_kind: string | null };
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
      isIssue: row.book?.comic_kind === "issue",
    });
  }

  const days = daysRes ?? dailyActivity(toStatEvents(await loadEvents(supabase, userId)), copies, timeZone);
  const monday = addDays(today, -weekday(today));
  const yearStats = yearSummary(shelfStats, days, year);
  const goal = goalRow
    ? yearGoal(goalRow.unit, goalRow.target, goalRow.unit === "books" ? yearStats.booksFinished : goalRow.done, today)
    : null;

  const streakInfo = streaks(streakDays(days, fixed), today);
  const lastSevenDays = Array.from({ length: 7 }, (_, i) => {
    const date = addDays(today, i - 6);
    return days.get(date) ?? { date, pages: 0, seconds: 0, listenedPages: 0, percent: 0, minutes: 0 };
  });

  return {
    timeZone,
    today,
    streaks: streakInfo,
    thisWeek: totalsBetween(days, monday, today),
    lastSevenDays,
    dailyGoal,
    dailyGoalUnit,
    dailyGoalMinutes,
    weekDaysGoal,
    rings: dailyRings(
      lastSevenDays,
      today,
      streakInfo,
      dailyGoalUnit === "minutes" ? dailyGoalMinutes : dailyGoal,
      weekDaysGoal,
      dailyGoalUnit,
    ),
    fixedDays: [...fixed].sort(),
    streakFix: streakFix(days, fixed, today),
    year: yearStats,
    heatmap: heatmap(days, today),
    allTime: {
      ...totalsBetween(days, "0000-01-01", "9999-12-31"),
      booksFinished: shelfStats.filter((s) => s.status === "finished" && !s.isIssue).length,
      issuesFinished: shelfStats.filter((s) => s.status === "finished" && s.isIssue).length,
    },
    hasActivity: days.size > 0,
    yearGoal: goal,
    goal: goal?.unit === "books" ? goalPace(goal.target, goal.finished, today) : null,
    upcomingGoal: nextYear
      ? { year: nextYear, goal: nextGoalRow ? { unit: nextGoalRow.unit, target: nextGoalRow.target } : null }
      : null,
    finishGoals: mergeFinishGoals(shelf, finishDates.own, finishDates.clubs),
    shelfGoals,
    paceGoal,
    weekAverages: weekAverages(days, today),
    dailyAverage: dailyAverage(days, today),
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

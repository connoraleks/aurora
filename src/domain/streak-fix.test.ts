import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { monthWrapData } from "./month-wrap";
import { streakCardData, yearCardData, type YearShelfRow } from "./share-card";
import { streaks, type DayActivity } from "./stats";
import {
  FIXES_PER_30_DAYS,
  FIX_DAYS_BACK,
  canFix,
  fixDayAction,
  fixDayLong,
  fixDayShort,
  fixError,
  fixNote,
  fixesLeft,
  showsStreakFix,
  streakFix,
} from "./streak-fix";

const read = (...dates: string[]) => new Map<string, DayActivity>(dates.map((date) => [date, { date, pages: 10, seconds: 0, listenedPages: 0, percent: 3 }]));

describe("fixing a missed day", () => {
  it("lists the week before today, oldest first, each read, fixed or missed", () => {
    const fix = streakFix(read("2026-12-18", "2026-12-16"), new Set(["2026-12-17"]), "2026-12-19");
    expect(fix.days.map((d) => d.date)).toEqual(["2026-12-12", "2026-12-13", "2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18"]);
    expect(fix.days.slice(-3).map((d) => d.state)).toEqual(["read", "fixed", "read"]);
    expect(fix.days[0].state).toBe("missed");
    expect(fix.left).toBe(FIXES_PER_30_DAYS - 1);
    expect(canFix(fix, "2026-12-15")).toBe(true);
    expect(canFix(fix, "2026-12-16")).toBe(false);
    expect(canFix(fix, "2026-12-19")).toBe(false);
  });

  it("counts fixes over the last 30 days against the cap", () => {
    expect(fixesLeft(["2026-12-18", "2026-12-01", "2026-11-19"], "2026-12-19")).toBe(FIXES_PER_30_DAYS - 2);
    expect(fixesLeft(["2026-12-18", "2026-12-17", "2026-12-16", "2026-12-15", "2026-12-14"], "2026-12-19")).toBe(0);
    expect(canFix(streakFix(read(), new Set(["2026-12-18", "2026-12-17", "2026-12-16", "2026-12-15"]), "2026-12-19"), "2026-12-14")).toBe(false);
  });

  it("keeps a streak going through a fixed day", () => {
    const days = read("2026-12-19", "2026-12-17");
    expect(streaks(days.keys(), "2026-12-19").current).toBe(1);
    expect(streaks(new Set([...days.keys(), "2026-12-18"]), "2026-12-19")).toEqual({ current: 3, longest: 3, atRisk: false });
  });

  it("lights a fixed day on the streak picture without adding pages", () => {
    const card = streakCardData(read("2026-12-19", "2026-12-17"), { current: 3, longest: 3, atRisk: false }, "2026-12-19", new Set(["2026-12-18"]))!;
    expect(card.strip.slice(-3)).toEqual([true, true, true]);
    expect(card.pagesInStreak).toBe(20);
  });

  it("carries a month's longest streak, but isn't a day read", () => {
    const data = monthWrapData([], read("2026-11-03", "2026-11-05"), "2026-11", new Set(["2026-11-04"]))!;
    expect(data.streak).toBe(3);
    expect(data.days).toBe(2);
  });

  it("is offered only when a day of the past week isn't read", () => {
    const all = read(...streakFix(read(), new Set(), "2026-12-19").days.map((d) => d.date));
    expect(showsStreakFix(streakFix(all, new Set(), "2026-12-19"), true)).toBe(false);
    expect(showsStreakFix(streakFix(read(), new Set(), "2026-12-19"), true)).toBe(true);
    expect(showsStreakFix(streakFix(read(), new Set(), "2026-12-19"), false)).toBe(false);
  });

  it("says the days and the limits in words", () => {
    expect(fixDayShort("2026-12-14")).toBe("Mon 14");
    expect(fixDayLong("2026-12-14")).toBe("Monday, December 14");
    expect(fixDayAction({ date: "2026-12-14", state: "missed" })).toBe("Monday, December 14: missed. Mark as read");
    expect(fixNote(1)).toContain("1 fix left");
    expect(fixNote(0)).toContain("No fixes left for now");
    expect(fixError("no_fixes_left")).toBe("You can fix up to 4 days in any 30.");
    expect(fixError("too_old")).toBe("You can fix a day from the past week.");
  });

  it("matches the database and the iPhone app", () => {
    const sql = readFileSync(join(__dirname, "../../supabase/migrations/20270305000100_private_books_streak_fixes.sql"), "utf8");
    expect(sql).toContain(`select ${FIX_DAYS_BACK}, ${FIXES_PER_30_DAYS};`);
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/StreakFix.swift"), "utf8");
    expect(swift).toContain(`static let daysBack = ${FIX_DAYS_BACK}`);
    expect(swift).toContain(`static let perThirtyDays = ${FIXES_PER_30_DAYS}`);
    expect(swift).toContain(fixNote(2).split(". ").slice(0, 2).join(". "));
  });
});

describe("private books on pictures", () => {
  const row = (over: Partial<YearShelfRow>): YearShelfRow => ({
    title: "A book",
    coverUrl: "https://covers.openlibrary.org/b/id/1-L.jpg",
    status: "finished",
    format: "physical",
    finishedOn: "2026-11-10",
    rating: null,
    pages: 300,
    seconds: null,
    isIssue: false,
    ...over,
  });

  it("count in the numbers but never show a cover or a title", () => {
    const rows = [
      row({ title: "Secret", coverUrl: "https://covers.openlibrary.org/b/id/2-L.jpg", rating: 10, hidden: true }),
      row({ title: "Open", rating: 8 }),
    ];
    const year = yearCardData(rows, 2026)!;
    expect(year.books).toBe(2);
    expect(year.covers).toEqual([{ title: "Open", url: "https://covers.openlibrary.org/b/id/1-L.jpg" }]);
    expect(year.topRated?.title).toBe("Open");
    const month = monthWrapData(rows, new Map(), "2026-11")!;
    expect(month.books).toBe(2);
    expect(month.covers).toHaveLength(1);
    expect(month.topRated?.title).toBe("Open");
  });
});

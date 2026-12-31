import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { DEFAULT_WEEK_DAYS_GOAL, WEEK_DAYS_MAX, WEEK_DAYS_MIN } from "./rings";
import { averageStars, formatStars, toStars, topMoods } from "./reviews";
import {
  addDays,
  dailyActivity,
  dayEffort,
  dayKey,
  describeFinish,
  estimateFinish,
  projectedPercent,
  describeGoalPace,
  goalPace,
  goalCount,
  goalPromptText,
  goalPromptYear,
  goalTargetText,
  goalYearFirst,
  upcomingGoalYear,
  goalUnitName,
  isGoalUnit,
  yearGoal,
  GOAL_LIMITS,
  GOAL_UNITS,
  formatHours,
  heatmap,
  readOnDay,
  shortAmount,
  streaks,
  totalsBetween,
  weekday,
  yearSummary,
  type StatCopy,
  type StatEvent,
} from "./stats";

const ev = (userBookId: string, percent: number, createdAt: string, extra: Partial<StatEvent> = {}): StatEvent => ({
  userBookId,
  percent,
  createdAt,
  format: "physical",
  source: "manual",
  ...extra,
});

describe("dates", () => {
  it("buckets instants by the reader's zone", () => {
    // 03:00 UTC on 10 March is still 9 March in Los Angeles.
    expect(dayKey("2027-03-10T03:00:00Z", "UTC")).toBe("2027-03-10");
    expect(dayKey("2027-03-10T03:00:00Z", "America/Los_Angeles")).toBe("2027-03-09");
  });

  it("treats a zone's other spellings the same, without keeping a copy of each", () => {
    expect(dayKey("2027-03-10T03:00:00Z", "america/los_angeles")).toBe("2027-03-09");
    for (let i = 0; i < 500; i++) expect(dayKey("2027-03-10T03:00:00Z", i % 2 ? "utc" : "Etc/UTC")).toBe("2027-03-10");
  });

  it("does calendar arithmetic", () => {
    expect(addDays("2027-02-28", 1)).toBe("2027-03-01");
    expect(addDays("2027-01-01", -1)).toBe("2026-12-31");
    expect(weekday("2026-12-07")).toBe(0); // a Monday
    expect(weekday("2026-12-13")).toBe(6);
  });
});

describe("dailyActivity", () => {
  const copies = new Map<string, StatCopy>([
    ["paper", { pages: 400, seconds: null }],
    ["audio", { pages: null, seconds: 36_000 }],
  ]);

  it("counts the change since the previous entry, in pages or time", () => {
    const days = dailyActivity(
      [
        ev("paper", 10, "2027-01-01T20:00:00Z"),
        ev("paper", 25, "2027-01-02T20:00:00Z"),
        ev("audio", 50, "2027-01-02T21:00:00Z", { format: "audiobook" }),
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-01-01")).toEqual({ date: "2027-01-01", pages: 40, seconds: 0, listenedPages: 0, percent: 10, minutes: 0 });
    expect(days.get("2027-01-02")).toEqual({ date: "2027-01-02", pages: 60, seconds: 18_000, listenedPages: 150, percent: 65, minutes: 300 });
  });

  it("sorts events and ignores corrections and imports", () => {
    const days = dailyActivity(
      [
        ev("paper", 30, "2027-01-02T10:00:00Z"),
        ev("paper", 50, "2027-01-01T10:00:00Z"), // logged first, by time
        ev("paper", 40, "2027-01-03T10:00:00Z"),
        ev("paper", 90, "2027-01-04T10:00:00Z", { source: "goodreads" }),
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-01-01")?.pages).toBe(200);
    expect(days.has("2027-01-02")).toBe(false); // went back to 30
    expect(days.has("2027-01-03")).toBe(false); // 40 is still behind the furthest point, 50
    expect(days.has("2027-01-04")).toBe(false);
  });

  it("doesn't count a book marked finished without any logging, but counts finishing a tracked one", () => {
    const days = dailyActivity(
      [
        ev("paper", 100, "2027-01-05T10:00:00Z"), // read years ago, shelved as finished today
        ev("audio", 80, "2027-01-04T10:00:00Z", { format: "audiobook" }),
        ev("audio", 100, "2027-01-05T11:00:00Z", { format: "audiobook" }),
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-01-05")).toEqual({ date: "2027-01-05", pages: 0, seconds: 7_200, listenedPages: 60, percent: 20, minutes: 120 });
  });

  it("counts listening as the share of the book heard times its page count", () => {
    const withPages = new Map<string, StatCopy>([
      ["paper", { pages: 400, seconds: null }],
      ["audio", { pages: 400, seconds: null }], // length unknown: logged by chapter or percent
    ]);
    const days = dailyActivity(
      [
        ev("paper", 10, "2027-01-01T10:00:00Z"),
        ev("audio", 10, "2027-01-01T11:00:00Z", { format: "audiobook" }),
      ],
      withPages,
      "UTC",
    );
    // Hearing 10% of a 400-page book counts the same as reading 10% of it.
    expect(days.get("2027-01-01")).toEqual({ date: "2027-01-01", pages: 40, seconds: 0, listenedPages: 40, percent: 20, minutes: 0 });
    expect(dayEffort(days.get("2027-01-01"))).toBe(80);
  });

  it("counts a log's own minutes as time read, over the audiobook time it moved", () => {
    const days = dailyActivity(
      [
        ev("paper", 10, "2027-01-01T10:00:00Z", { minutes: 25 }),
        ev("paper", 20, "2027-01-01T20:00:00Z"), // no timer: pages only
        ev("audio", 10, "2027-01-01T21:00:00Z", { format: "audiobook" }), // 3,600 s heard
        ev("audio", 20, "2027-01-01T22:00:00Z", { format: "audiobook", minutes: 40 }), // timed at speed
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-01-01")).toMatchObject({ pages: 80, seconds: 7_200, minutes: 25 + 60 + 40 });
  });

  it("counts a timed sitting that didn't move the place as a reading day with only its time", () => {
    const days = dailyActivity(
      [
        ev("paper", 50, "2027-01-01T10:00:00Z"),
        ev("paper", 40, "2027-01-02T10:00:00Z", { minutes: 30 }), // a re-read, behind the furthest point
        ev("audio", 100, "2027-01-03T10:00:00Z", { format: "audiobook", minutes: 15 }), // first log is the finish
        ev("paper", 60, "2027-01-04T10:00:00Z", { minutes: 20, source: "goodreads" }), // imports never count
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-01-02")).toEqual({ date: "2027-01-02", pages: 0, seconds: 0, listenedPages: 0, percent: 0, minutes: 30 });
    expect(days.get("2027-01-03")?.minutes).toBe(15);
    expect(days.has("2027-01-04")).toBe(false);
    expect(dayEffort(days.get("2027-01-02"))).toBe(0);
    expect(readOnDay(days.get("2027-01-02"))).toBe(true);
    expect(shortAmount(days.get("2027-01-02")!)).toBe("30m");
  });

  it("still counts percent when the copy's size is unknown", () => {
    const days = dailyActivity([ev("mystery", 12.5, "2027-01-01T10:00:00Z", { format: "ebook" })], copies, "UTC");
    expect(days.get("2027-01-01")).toMatchObject({ pages: 0, seconds: 0, listenedPages: 0, percent: 12.5 });
  });
});

describe("dailyActivity with a reader app jumping around", () => {
  const copies = new Map<string, StatCopy>([["ebook", { pages: 700, seconds: null }]]);

  it("doesn't count pages again after reopening at the start and jumping back", () => {
    const days = dailyActivity(
      [
        ev("ebook", 60, "2027-01-01T10:00:00Z", { format: "ebook" }),
        ev("ebook", 0.3, "2027-01-02T10:00:00Z", { format: "ebook", source: "in_app" }),
        ev("ebook", 60, "2027-01-02T10:05:00Z", { format: "ebook", source: "in_app" }),
        ev("ebook", 62, "2027-01-02T11:00:00Z", { format: "ebook", source: "in_app" }),
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-01-02")?.pages).toBe(14); // only 60 -> 62
  });

  it("counts a re-read after finishing", () => {
    const days = dailyActivity(
      [
        ev("ebook", 100, "2027-01-01T10:00:00Z", { format: "ebook" }),
        ev("ebook", 0, "2027-02-01T10:00:00Z", { format: "ebook" }),
        ev("ebook", 10, "2027-02-02T10:00:00Z", { format: "ebook" }),
      ],
      copies,
      "UTC",
    );
    expect(days.get("2027-02-02")?.pages).toBe(70);
  });
});

describe("streaks", () => {
  it("counts through today or yesterday", () => {
    const days = ["2027-01-01", "2027-01-02", "2027-01-03", "2027-01-05", "2027-01-06"];
    expect(streaks(days, "2027-01-06")).toEqual({ current: 2, longest: 3, atRisk: false });
    expect(streaks(days, "2027-01-07")).toEqual({ current: 2, longest: 3, atRisk: true });
    expect(streaks(days, "2027-01-08")).toEqual({ current: 0, longest: 3, atRisk: false });
    expect(streaks([], "2027-01-08")).toEqual({ current: 0, longest: 0, atRisk: false });
  });
});

describe("heatmap", () => {
  it("lays out Monday-first weeks ending this week", () => {
    const days = new Map([["2026-12-08", { date: "2026-12-08", pages: 35, seconds: 0, listenedPages: 0, percent: 9 }]]);
    const grid = heatmap(days, "2026-12-09", 2);
    expect(grid).toHaveLength(2);
    expect(grid[0][0].date).toBe("2026-11-30");
    expect(grid[1][1]).toMatchObject({ date: "2026-12-08", level: 3, future: false });
    expect(grid[1][3]).toMatchObject({ date: "2026-12-10", level: 0, future: true });
  });
});

describe("yearSummary", () => {
  it("totals a year's finishes and reading", () => {
    const days = new Map([
      ["2026-12-31", { date: "2026-12-31", pages: 100, seconds: 0, listenedPages: 0, percent: 10 }],
      ["2027-02-01", { date: "2027-02-01", pages: 20, seconds: 600, listenedPages: 0, percent: 10 }],
    ]);
    const s = yearSummary(
      [
        { status: "finished", format: "physical", finishedOn: "2027-02-01", pages: 300, seconds: null },
        { status: "finished", format: "audiobook", finishedOn: "2027-02-20", pages: null, seconds: 36_000 },
        { status: "finished", format: null, finishedOn: "2026-12-30", pages: 100, seconds: null },
        { status: "did_not_finish", format: "ebook", finishedOn: "2027-03-01", pages: 200, seconds: null },
        { status: "reading", format: "ebook", finishedOn: null, pages: 200, seconds: null },
      ],
      days,
      2027,
    );
    expect(s).toMatchObject({
      booksFinished: 2,
      finishedPages: 300,
      finishedSeconds: 36_000,
      didNotFinish: 1,
      pages: 20,
      seconds: 600,
      activeDays: 1,
    });
    expect(s.finishedByMonth[1]).toBe(2);
    expect(s.finishedByFormat).toEqual({ physical: 1, ebook: 0, audiobook: 1, unknown: 0 });
    expect(totalsBetween(days, "2026-01-01", "2027-12-31").activeDays).toBe(2);
  });

  it("counts comic issues apart from books, keeping their pages", () => {
    const s = yearSummary(
      [
        { status: "finished", format: "physical", finishedOn: "2027-02-01", pages: 300, seconds: null },
        { status: "finished", format: "ebook", finishedOn: "2027-02-02", pages: 24, seconds: null, isIssue: true },
        { status: "finished", format: "ebook", finishedOn: "2027-02-03", pages: 24, seconds: null, isIssue: true },
      ],
      new Map(),
      2027,
    );
    expect(s).toMatchObject({ booksFinished: 1, issuesFinished: 2, finishedPages: 348 });
    expect(s.finishedByMonth[1]).toBe(1);
  });

  it("formats listening time", () => {
    expect(formatHours(45 * 60)).toBe("45m");
    expect(formatHours(200 * 60)).toBe("3h 20m");
    expect(formatHours(12 * 3600 + 120)).toBe("12h");
  });
});

describe("goalPace", () => {
  it("compares finishes with an even pace through the year", () => {
    // 1 July 2027 is day 182 of 365: an even pace for 24 books is ~11.97.
    expect(goalPace(24, 12, "2027-07-01")).toMatchObject({ status: "on_track", delta: 0, percent: 50 });
    expect(goalPace(24, 14, "2027-07-01")).toMatchObject({ status: "ahead", delta: 2 });
    const behind = goalPace(24, 9, "2027-07-01");
    expect(behind).toMatchObject({ status: "behind", delta: -2 });
    expect(behind.perMonthNeeded).toBe(2.5);
    expect(describeGoalPace(behind)).toBe("2 books behind pace. About 2.5 a month gets you there.");
    expect(describeGoalPace(goalPace(24, 14, "2027-12-09"))).toBe("10 to go, 22 days left.");
    expect(goalPace(24, 26, "2027-11-01")).toMatchObject({ status: "done", percent: 100, perMonthNeeded: 0 });
    expect(describeGoalPace(goalPace(1, 1, "2027-01-02"))).toBe("Goal reached!");
    expect(describeGoalPace(goalPace(24, 13, "2027-07-01"))).toBe("1 book ahead of schedule");
  });

  it("rounds the percent down", () => {
    expect(goalPace(3, 2, "2027-07-01").percent).toBe(66);
    expect(goalPace(1000, 999, "2027-12-31", "pages").percent).toBe(99);
  });

  // The same cases as ReadingStatsTests.testYearGoalWording on iPhone.
  it("measures a pages or hours goal in its own unit, with 2% of slack", () => {
    // An even pace for 10,000 pages on 1 July is ~4,986.
    const behind = yearGoal("pages", 10_000, 4000, "2027-07-01");
    expect(behind).toMatchObject({ unit: "pages", status: "behind", delta: -986, perMonthNeeded: 1000, percent: 40 });
    expect(describeGoalPace(behind)).toBe("986 pages behind pace. About 1,000 a month gets you there.");
    // 86 pages short is inside the 200-page slack.
    expect(yearGoal("pages", 10_000, 4900, "2027-07-01")).toMatchObject({ status: "on_track", delta: -86, percent: 49 });
    expect(describeGoalPace(yearGoal("pages", 10_000, 4900, "2027-07-01"))).toBe("Right on track");
    expect(describeGoalPace(yearGoal("pages", 5000, 6200, "2027-11-01"))).toBe("Goal smashed, 1,200 over.");
    expect(describeGoalPace(yearGoal("pages", 10_000, 9000, "2027-12-09"))).toBe("1,000 to go, 22 days left.");
    // An even pace for 100 hours on 1 July is ~49.9.
    expect(describeGoalPace(yearGoal("hours", 100, 60, "2027-07-01"))).toBe("10 hours ahead of schedule");
    expect(yearGoal("hours", 100, 51, "2027-07-01").status).toBe("on_track");
    const slow = yearGoal("hours", 100, 40, "2027-07-01");
    expect(slow).toMatchObject({ status: "behind", delta: -9, perMonthNeeded: 10 });
    expect(describeGoalPace(slow)).toBe("9 hours behind pace. About 10 a month gets you there.");
  });

  it("says how far along a goal is in its unit", () => {
    expect(goalCount({ target: 24, finished: 3 })).toBe("3 of 24 books");
    expect(goalCount({ unit: "pages", target: 5000, finished: 1200 })).toBe("1,200 of 5,000 pages");
    expect(goalCount({ unit: "hours", target: 1, finished: 0 })).toBe("0 of 1 hour");
    expect(goalUnitName("books", 1)).toBe("book");
    expect(isGoalUnit("pages")).toBe(true);
    expect(isGoalUnit("chapters")).toBe(false);
  });

  it("allows what the database allows", () => {
    const sql = readFileSync("supabase/migrations/20270217000100_own_goals.sql", "utf8");
    expect(sql).toContain(`when 'pages' then ${GOAL_LIMITS.pages.max} else ${GOAL_LIMITS.hours.max} end`);
    expect(sql).toContain("unit in ('pages', 'hours')");
    expect(readFileSync("supabase/migrations/20261209000400_reading_goals.sql", "utf8")).toContain(`books between 1 and ${GOAL_LIMITS.books.max}`);
    expect(GOAL_UNITS).toEqual(["books", "pages", "hours"]);
  });

  it("matches the iPhone app's units and limits", () => {
    const swift = readFileSync("ios/Aurora/Domain/YearGoal.swift", "utf8");
    expect(swift).toContain("case books, pages, hours");
    const numbers = (name: string) =>
      [...(swift.split(`var ${name}: Int {`)[1]?.split("}")[0] ?? "").matchAll(/case \.(\w+): ([\d_]+)/g)].map((m) => [m[1], Number(m[2].replaceAll("_", ""))]);
    expect(numbers("max")).toEqual(GOAL_UNITS.map((u) => [u, GOAL_LIMITS[u].max]));
    expect(numbers("suggest")).toEqual(GOAL_UNITS.map((u) => [u, GOAL_LIMITS[u].suggest]));
    // The week ring's range and default.
    expect(swift).toContain(`static let standard = ${DEFAULT_WEEK_DAYS_GOAL}`);
    expect(swift).toContain(`static let range = ${WEEK_DAYS_MIN} ... ${WEEK_DAYS_MAX}`);
  });
});

describe("next year's goal", () => {
  it("can be set ahead all through December, and only then", () => {
    expect(upcomingGoalYear("2026-11-30")).toBeNull();
    expect(upcomingGoalYear("2026-12-01")).toBe(2027);
    expect(upcomingGoalYear("2026-12-31")).toBe(2027);
    expect(upcomingGoalYear("2027-01-01")).toBeNull();
  });

  // The same cases as testSettingsShowsOneGoalForBothYears in YearGoalTests.swift.
  it("comes first only when this year has none", () => {
    const books = { unit: "books", target: 30 } as const;
    const pages = { unit: "pages", target: 5000 } as const;
    expect(goalYearFirst(2026, books, { year: 2027, goal: pages })).toBe(2026);
    expect(goalYearFirst(2026, books, { year: 2027, goal: null })).toBe(2026);
    expect(goalYearFirst(2026, null, { year: 2027, goal: pages })).toBe(2027);
    expect(goalYearFirst(2026, null, { year: 2027, goal: null })).toBe(2027);
    expect(goalYearFirst(2027, null, null)).toBe(2027);
  });

  it("is named by its number and unit", () => {
    expect(goalTargetText({ unit: "books", target: 24 })).toBe("24 books");
    expect(goalTargetText({ unit: "pages", target: 5000 })).toBe("5,000 pages");
    expect(goalTargetText({ unit: "hours", target: 1 })).toBe("1 hour");
  });

  // Home's "Set your 2027 reading goal" card, for both apps.
  it("is asked for on Home in December and January, until it's set or closed", () => {
    const books = { unit: "books", target: 30 } as const;
    const ask = (today: string, reader: Partial<Parameters<typeof goalPromptYear>[1]> = {}) => {
      const next = upcomingGoalYear(today);
      return goalPromptYear(today, { goal: null, upcoming: next ? { year: next, goal: null } : null, hasBook: true, closedFor: null, ...reader });
    };
    expect(ask("2026-11-30")).toBeNull();
    expect(ask("2026-12-01")).toBe(2027);
    expect(ask("2027-01-01")).toBe(2027);
    expect(ask("2027-01-31")).toBe(2027);
    expect(ask("2027-02-01")).toBeNull();
    // This year's goal says nothing about next year's.
    expect(ask("2026-12-31", { goal: books })).toBe(2027);
    expect(ask("2026-12-31", { upcoming: { year: 2027, goal: books } })).toBeNull();
    expect(ask("2027-01-01", { goal: books })).toBeNull();
    // Closed in December stays closed in January, and the next New Year asks again.
    expect(ask("2027-01-01", { closedFor: 2027 })).toBeNull();
    expect(ask("2027-12-01", { closedFor: 2027 })).toBe(2028);
    // Nothing on the shelf yet: Getting started comes first.
    expect(ask("2027-01-01", { hasBook: false })).toBeNull();
  });

  it("is asked for in the same words on iPhone", () => {
    const swift = readFileSync("ios/Aurora/Home/HomeView.swift", "utf8");
    for (const later of [true, false]) expect(swift).toContain(`"${goalPromptText(later)}"`);
  });

  // ios/Aurora/Domain/YearGoal.swift offers the same year in the same month.
  it("is offered in the same month on iPhone", () => {
    const swift = readFileSync("ios/Aurora/Domain/YearGoal.swift", "utf8");
    expect(swift).toContain('today.dropFirst(5).prefix(2) == "12"');
  });
});

describe("estimateFinish", () => {
  const paper = { percent: 40, format: "physical" as const, pages: 300, seconds: null };
  const at = (percent: number, date: string) => ({ percent, createdAt: `${date}T20:00:00Z` });

  it("says what's left in the reader's units", () => {
    expect(estimateFinish([], paper, "2027-03-10", "UTC").remaining).toBe("180 pages left");
    expect(estimateFinish([], { percent: 75, format: "audiobook", pages: null, seconds: 36_000 }, "2027-03-10", "UTC").remaining).toBe("2h 30m left");
    expect(estimateFinish([], { percent: 33.3, format: "ebook", pages: null, seconds: null }, "2027-03-10", "UTC").remaining).toBe("67% to go");
  });

  it("projects a finish date from the last month's pace", () => {
    // 10% -> 40% over 10 days: 3% a day, 60% left = 20 days.
    const est = estimateFinish([at(10, "2027-03-01"), at(25, "2027-03-05"), at(40, "2027-03-10")], paper, "2027-03-11", "UTC");
    expect(est.percentPerDay).toBeCloseTo(3, 5);
    expect(est).toMatchObject({ daysLeft: 20, finishDate: "2027-03-31" });
    expect(describeFinish(est, "2027-03-11")).toBe("Done by Wed, Mar 31 at your pace");
    expect(projectedPercent(est, 40, "2027-03-11", "2027-03-16")).toBe(55);
  });

  it("measures from the window start when older history exists, and gives up when stalled", () => {
    const est = estimateFinish([at(0, "2027-01-01"), at(40, "2027-03-01")], paper, "2027-03-11", "UTC");
    // 40% over the 30-day window: 1.33% a day, 60% left = 45 days.
    expect(est.daysLeft).toBe(45);
    expect(estimateFinish([at(40, "2027-03-01")], paper, "2027-03-11", "UTC").daysLeft).toBeNull();
    expect(estimateFinish([at(40, "2027-01-01")], paper, "2027-03-11", "UTC").daysLeft).toBeNull();
    // One entry, but the shelf says it was started 4 days before: 10% a day.
    expect(estimateFinish([at(40, "2027-03-05")], { ...paper, startedOn: "2027-03-07" }, "2027-03-11", "UTC").daysLeft).toBeNull();
    expect(estimateFinish([at(40, "2027-03-10")], { ...paper, startedOn: "2027-03-07" }, "2027-03-11", "UTC").daysLeft).toBe(6);
  });

  it("uses the last entry of a day, whatever order the entries come in", () => {
    const newestFirst = [
      { percent: 40, createdAt: "2027-03-10T21:00:00Z" },
      { percent: 30, createdAt: "2027-03-10T09:00:00Z" },
      { percent: 10, createdAt: "2027-03-01T20:00:00Z" },
    ];
    const est = estimateFinish(newestFirst, paper, "2027-03-11", "UTC");
    expect(est.percentPerDay).toBeCloseTo(3, 5); // 10% -> 40% over 10 days
  });

  it("phrases near finishes", () => {
    const soon = { remaining: "", percentPerDay: 50, daysLeft: 1, finishDate: "2027-03-12" };
    expect(describeFinish(soon, "2027-03-11")).toBe("Could finish tomorrow");
    expect(describeFinish({ ...soon, daysLeft: 4, finishDate: "2027-03-15" }, "2027-03-11")).toBe("Done by Monday at your pace");
  });
});

describe("reviews", () => {
  it("converts and averages half-star ratings", () => {
    expect(toStars(7)).toBe(3.5);
    expect(formatStars(7)).toBe("3.5 stars");
    expect(formatStars(2)).toBe("1 star");
    expect(averageStars([8, 9, null])).toBe(4.3);
    expect(averageStars([null])).toBeNull();
  });

  it("finds the most common moods", () => {
    expect(topMoods([["dark", "tense"], ["tense", "sad"], ["tense", "dark"], ["spooky"]])).toEqual(["tense", "dark", "sad"]);
  });
});

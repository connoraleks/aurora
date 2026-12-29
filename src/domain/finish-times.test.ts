import { describe, expect, it } from "vitest";
import {
  courseLine,
  fastestFinish,
  finishedLines,
  overallSpeeds,
  paceNote,
  pagesADay,
  quickDetail,
  readingLine,
  speedDetail,
  speedLabel,
  speedText,
  speedValue,
  type BookSpeed,
  type FinishTime,
} from "./finish-times";

// The same cases as ios/AuroraTests/FinishTimesTests.swift.

const time = (user: string, name: string, days: number | null, more: Partial<FinishTime> = {}): FinishTime => ({
  user_id: user,
  username: user,
  display_name: name,
  avatar_url: null,
  format: "ebook",
  place: days == null ? null : 1,
  days,
  day: null,
  progress_percent: null,
  ...more,
});
const speed = (more: Partial<BookSpeed>): BookSpeed => ({ book_id: "b", title: "Book", cover_url: null, listening: false, pages: 301, seconds: 25_200, speed: null, estimated: false, ...more });

describe("while you read", () => {
  it("says the day and where it's heading", () => {
    expect(courseLine("2026-12-20", "2026-12-28", "2026-12-24")).toBe("Day 5, on course for 9 days");
    expect(courseLine("2026-12-24", null, "2026-12-24")).toBe("Day 1");
    expect(courseLine("2026-12-24", "2026-12-24", "2026-12-24")).toBe("Day 1, on course for 1 day");
  });

  it("says nothing without a start, or months later", () => {
    expect(courseLine(null, "2026-12-28", "2026-12-24")).toBeNull();
    expect(courseLine("2026-12-25", null, "2026-12-24")).toBeNull();
    expect(courseLine("2026-06-01", "2027-01-20", "2026-12-24")).toBeNull();
    expect(courseLine("2026-12-20", "2027-12-24", "2026-12-24")).toBe("Day 5");
  });

  it("names the quickest of the others", () => {
    expect(paceNote([time("me", "Connor", 3)], "me")).toBeNull();
    expect(paceNote([time("me", "Connor", 3), time("p", "Priya Shah", 7)], "me")?.text).toBe("Priya finished it in 7 days");
    expect(paceNote([time("p", "Priya Shah", 7), time("l", "Leo", 1), time("a", "Ana", null, { day: 4 })], "me")?.text).toBe("Quickest so far: Leo, in a day");
  });
});

describe("finished", () => {
  it("leads with the days, then the dates and sittings", () => {
    const days = ["2026-12-20", "2026-12-21", "2026-12-21", "2026-12-28"];
    expect(finishedLines("2026-12-20", "2026-12-28", days, "2026-12-29")).toEqual({ title: "Read in 9 days", detail: "Dec 20 to Dec 28 · 3 sittings" });
    expect(finishedLines("2026-12-28", "2026-12-28", ["2026-12-28"], "2026-12-29")).toEqual({ title: "Read in a day", detail: "Dec 28" });
  });

  it("shows a year only when it isn't this one", () => {
    expect(finishedLines("2025-12-20", "2025-12-28", [], "2026-12-29").detail).toBe("Dec 20 to Dec 28, 2025");
    expect(finishedLines("2025-12-20", "2026-01-02", [], "2026-12-29").detail).toBe("Dec 20, 2025 to Jan 2");
  });

  it("falls back to the finish day", () => {
    expect(finishedLines(null, "2026-12-28", ["2026-12-28"], "2026-12-29")).toEqual({ title: "Finished Dec 28", detail: null });
    expect(finishedLines("2026-12-29", "2026-12-28", [], "2026-12-29").title).toBe("Finished Dec 28");
    expect(finishedLines(null, null, ["2026-12-27", "2026-12-28"], "2026-12-29")).toEqual({ title: "Finished", detail: "2 sittings" });
  });
});

describe("people", () => {
  it("says how far along someone reading is", () => {
    expect(readingLine({ day: 4, progress_percent: 71.6 })).toBe("is on day 4, at 71%");
  });

  it("names a club's fastest, you first, with ties", () => {
    const you = time("me", "Connor", 4, { format: "physical" });
    const ana = time("a", "Ana Reyes", 6, { place: 2 });
    expect(fastestFinish([you], "me")).toBeNull();
    expect(fastestFinish([you, ana], "me")).toEqual({ title: "Fastest finish: you", detail: "4 days, on paper" });
    expect(fastestFinish([you, ana], "a")?.title).toBe("Fastest finish: Connor");
    expect(fastestFinish([time("a", "Ana Reyes", 4), you], "me")).toEqual({ title: "Fastest finish: you and Ana", detail: "4 days" });
    expect(fastestFinish(["a", "b", "c", "d"].map((id) => time(id, id, 4)), "me")?.title).toBe("Fastest finish: a tie of 4");
  });
});

describe("speed", () => {
  it("is whole pages an hour, with what it comes from", () => {
    expect(speedValue(speed({}))).toBe("43");
    expect(speedDetail(speed({}))).toBe("301 pages in 7h 0m");
    expect(speedLabel(speed({}))).toBe("pages an hour, reading");
    const heard = speed({ listening: true, speed: 1.5, pages: 31, seconds: 2400 });
    expect(speedValue(heard)).toBe("47");
    expect(speedDetail(heard)).toBe("31 pages in 40m, at 1.5×");
    expect(speedLabel(heard)).toBe("pages an hour, listening at 1.5×");
    expect(speedLabel({ listening: true, speed: null })).toBe("pages an hour, listening");
  });

  it("marks an estimate", () => {
    const guess = speed({ listening: true, estimated: true, speed: 2, pages: 310, seconds: 18_000 });
    expect(speedValue(guess)).toBe("about 62");
    expect(speedDetail(guess)).toBe("Estimate, from 2× in your last screenshot");
  });

  it("writes a speed plainly", () => {
    expect([2, 1.25, 1.04, 0.75].map(speedText)).toEqual(["2×", "1.25×", "1.05×", "0.75×"]);
  });

  it("adds books up, and only estimates when nothing was measured", () => {
    const measured = [speed({ listening: true, pages: 40, seconds: 3600, speed: 1 }), speed({ listening: true, pages: 80, seconds: 3600, speed: 2 })];
    const guess = speed({ listening: true, estimated: true, speed: 3, pages: 310, seconds: 12_000 });
    const all = overallSpeeds([guess, ...measured, speed({ pages: 50, seconds: 3600 }), speed({ pages: 30, seconds: 3600 })]);
    expect(all.reading).toMatchObject({ pages: 80, seconds: 7200 });
    expect(all.listening).toMatchObject({ pages: 120, seconds: 7200, speed: 1.5, estimated: false });
    expect(overallSpeeds([guess, { ...guess, speed: 1 }]).listening).toBe(guess);
    expect(overallSpeeds([])).toEqual({ reading: null, listening: null });
  });
});

describe("quickest reads", () => {
  it("are in pages a day", () => {
    expect(pagesADay({ pages: 357, days: 4 })).toBe("89 a day");
    expect(quickDetail({ pages: 357, days: 4 })).toBe("357 pages in 4 days");
    expect(quickDetail({ pages: 1, days: 1 })).toBe("1 page in 1 day");
  });
});

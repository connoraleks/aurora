import { describe, expect, it } from "vitest";
import { addDays, dayKey, daysBetween, formatDay, localToday, shortDay, weekday } from "./days";

describe("days", () => {
  it("says which day an instant falls on where the reader is", () => {
    expect(dayKey("2026-12-24T03:30:00Z", "America/New_York")).toBe("2026-12-23");
    expect(dayKey(new Date("2026-12-24T03:30:00Z"), "Europe/Paris")).toBe("2026-12-24");
    expect(dayKey(Date.parse("2026-12-24T23:30:00Z"), "Asia/Tokyo")).toBe("2026-12-25");
  });

  it("counts across months, leap days and clock changes", () => {
    expect(addDays("2028-02-28", 2)).toBe("2028-03-01");
    expect(addDays("2026-01-01", -1)).toBe("2025-12-31");
    expect(daysBetween("2026-03-07", "2026-03-09")).toBe(2);
    expect(weekday("2026-12-28")).toBe(0);
  });

  it("shows a day as that day, wherever it's read", () => {
    expect(shortDay("2026-12-24")).toBe("Dec 24");
    expect(formatDay("2026-12-24", { weekday: "short", month: "long", day: "numeric", year: "numeric" })).toBe("Thu, December 24, 2026");
    // A date and time from the database counts as its day.
    expect(shortDay("2026-12-24T00:00:00+00:00")).toBe("Dec 24");
  });

  it("reads today off the browser's own clock", () => {
    expect(localToday(new Date(2026, 0, 5, 23, 59))).toBe("2026-01-05");
  });
});

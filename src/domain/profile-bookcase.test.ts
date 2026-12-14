import { describe, expect, it } from "vitest";
import {
  changeProfileBookcase,
  cleanPins,
  DEFAULT_PROFILE_BOOKCASE,
  MAX_PINNED,
  parseProfileBookcase,
  parseProfileBookcaseForm,
  pinChoices,
  pinnable,
  pinSections,
  profileArrangeBy,
  profileArrangement,
  togglePin,
  withoutDates,
} from "./profile-bookcase";

describe("how others see your bookcase", () => {
  it("reads the server's row, falling back to the defaults", () => {
    expect(parseProfileBookcase(null)).toEqual(DEFAULT_PROFILE_BOOKCASE);
    expect(parseProfileBookcase({})).toEqual(DEFAULT_PROFILE_BOOKCASE);
    expect(parseProfileBookcase({ arrange: "colour", stack_series: "yes", show_dates: null, pinned: "x" })).toEqual(DEFAULT_PROFILE_BOOKCASE);
    expect(parseProfileBookcase({ arrange: "author", stack_series: true, show_dates: false, pinned: ["author-le-guin", "author-le-guin", 3] })).toEqual({
      arrange: "author",
      stackSeries: true,
      showDates: false,
      pinned: ["author-le-guin"],
    });
  });

  it("keeps pins unique and capped", () => {
    expect(cleanPins(["a", "", "a", null, "b"])).toEqual(["a", "b"]);
    expect(cleanPins(Array.from({ length: 40 }, (_, i) => `series-${i}`))).toHaveLength(MAX_PINNED);
  });

  it("arranges by status instead of year once the dates are hidden", () => {
    expect(profileArrangeBy({ ...DEFAULT_PROFILE_BOOKCASE })).toBe("status");
    expect(profileArrangeBy({ ...DEFAULT_PROFILE_BOOKCASE, arrange: "year" })).toBe("year");
    expect(profileArrangeBy({ ...DEFAULT_PROFILE_BOOKCASE, arrange: "year", showDates: false })).toBe("status");
    expect(profileArrangeBy({ ...DEFAULT_PROFILE_BOOKCASE, arrange: "series", showDates: false })).toBe("series");
    expect(profileArrangement({ ...DEFAULT_PROFILE_BOOKCASE, arrange: "year", showDates: false, stackSeries: true })).toEqual({
      by: "status",
      order: "recent",
      stackSeries: true,
    });
    // Your shelves show in your own order.
    expect(profileArrangement({ ...DEFAULT_PROFILE_BOOKCASE, arrange: "shelves" })).toEqual({ by: "shelves", order: "mine", stackSeries: false });
  });

  it("puts pinned groups first, in pinned order", () => {
    const sections = [{ key: "series-a" }, { key: "series-b" }, { key: "series-c" }, { key: "standalone" }];
    expect(pinSections(sections, []).map((s) => s.key)).toEqual(["series-a", "series-b", "series-c", "standalone"]);
    expect(pinSections(sections, ["series-c", "series-gone", "series-a"]).map((s) => s.key)).toEqual(["series-c", "series-a", "series-b", "standalone"]);
  });

  it("offers groups to pin, not statuses or years", () => {
    expect(["series-dune", "author-le-guin", "genre-fantasy", "shelf-123"].every(pinnable)).toBe(true);
    expect(["reading", "finished-2025", "finished", "standalone", "series", "author-single", "genre-none", "unshelved"].some(pinnable)).toBe(false);
    const sections = [
      { key: "series-a", title: "A", entries: [] },
      { key: "series-b", title: "B", entries: [] },
      { key: "standalone", title: "Not in a series", entries: [] },
    ];
    expect(pinChoices(sections, ["series-b"])).toEqual([
      { key: "series-b", title: "B", pinned: true },
      { key: "series-a", title: "A", pinned: false },
    ]);
  });

  it("blanks dates for the owner's preview", () => {
    const entry = { id: "1", status: "finished" as const, rating: null, finished_on: "2025-01-01", started_on: "2024-12-01", updated_at: "x", book: { title: "t", authors: [] } };
    expect(withoutDates([entry])[0]).toMatchObject({ finished_on: null, started_on: null, id: "1" });
  });

  it("reads the sheet's form", () => {
    expect(parseProfileBookcaseForm({ arrange: "series", stackSeries: "on", showDates: null, pinned: ["series-a", "reading", "series-a"] })).toEqual({
      bookcase_arrange: "series",
      bookcase_stack_series: true,
      bookcase_show_dates: false,
      bookcase_pinned: ["series-a"],
    });
    expect(parseProfileBookcaseForm({ arrange: "colour", stackSeries: null, showDates: "on", pinned: [] })).toHaveProperty("error");
  });

  it("pins up to the limit, letting go of pins that no longer show first", () => {
    expect(togglePin(["series-dune"], "author-le-guin", true, [])).toEqual({ pinned: ["series-dune", "author-le-guin"] });
    expect(togglePin(["series-dune", "author-le-guin"], "series-dune", false, [])).toEqual({ pinned: ["author-le-guin"] });
    expect(togglePin([], "finished-2026", true, [])).toHaveProperty("error");
    const full = Array.from({ length: MAX_PINNED }, (_, i) => `series-${i}`);
    expect(togglePin(full, "series-new", true, [...full, "series-new"])).toHaveProperty("error");
    // "series-3" is gone from the bookcase: it makes room.
    const showing = [...full.filter((k) => k !== "series-3"), "series-new"];
    expect(togglePin(full, "series-new", true, showing)).toEqual({ pinned: [...full.filter((k) => k !== "series-3"), "series-new"] });
  });

  it("moves Year read to Status when the dates are hidden, and keeps them hidden", () => {
    expect(changeProfileBookcase({ ...DEFAULT_PROFILE_BOOKCASE, arrange: "year" }, { showDates: false })).toMatchObject({ arrange: "status", showDates: false });
    const hidden = { ...DEFAULT_PROFILE_BOOKCASE, arrange: "series" as const, showDates: false };
    expect(changeProfileBookcase(hidden, { arrange: "year" })).toMatchObject({ arrange: "series", showDates: false });
    expect(changeProfileBookcase(hidden, { showDates: true })).toMatchObject({ arrange: "series", showDates: true });
    expect(changeProfileBookcase(hidden, { stackSeries: true })).toMatchObject({ arrange: "series", stackSeries: true });
  });
});

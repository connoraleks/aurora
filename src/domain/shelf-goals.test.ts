import { describe, expect, it } from "vitest";
import { countFinished, goalOrder, shelfGoalLine, shelfGoalPace } from "./shelf-goals";

const today = "2026-12-24";

describe("shelfGoalLine", () => {
  it("counts the shelf's finished books, by the day if there is one", () => {
    const count = countFinished(["finished", "reading", "finished", "want_to_read", "did_not_finish"]);
    expect(count).toEqual({ finished: 2, total: 5 });
    expect(shelfGoalLine(count, "2027-03-20", today)).toBe("2 of 5 finished, by March 20");
    expect(shelfGoalLine(count, null, today)).toBe("2 of 5 finished");
    expect(shelfGoalLine(count, "2026-12-01", today)).toBe("2 of 5 finished. December 1 has passed.");
  });

  it("says when they are all read, and when the shelf is empty", () => {
    expect(shelfGoalLine({ finished: 5, total: 5 }, "2027-03-20", today)).toBe("All 5 finished");
    expect(shelfGoalLine({ finished: 1, total: 1 }, null, today)).toBe("Finished");
    expect(shelfGoalLine({ finished: 0, total: 0 }, null, today)).toBe("Nothing on this shelf yet");
  });
});

describe("goalOrder", () => {
  it("puts finished books first, then the one being read, and keeps the shelf's order otherwise", () => {
    const books = ["want_to_read", "finished", "did_not_finish", "reading", "finished"].map((status, id) => ({ id, status }));
    expect(goalOrder(books).map((b) => b.id)).toEqual([1, 4, 3, 0, 2]);
  });
});

describe("shelfGoalPace", () => {
  it("says how often to finish one, never slower than it takes", () => {
    // 87 days, today and the last day included.
    expect(shelfGoalPace({ finished: 2, total: 5 }, "2027-03-20", today)).toBe("One every 4 weeks gets you there");
    expect(shelfGoalPace({ finished: 0, total: 8 }, "2027-03-20", today)).toBe("One every 10 days gets you there");
    expect(shelfGoalPace({ finished: 0, total: 3 }, "2026-12-26", today)).toBe("One a day gets you there");
    expect(shelfGoalPace({ finished: 0, total: 5 }, "2026-12-25", today)).toBe("3 a day gets you there");
    expect(shelfGoalPace({ finished: 4, total: 5 }, "2027-03-20", today)).toBe("One to go");
  });

  it("says nothing without a day ahead or with nothing left", () => {
    expect(shelfGoalPace({ finished: 2, total: 5 }, null, today)).toBeNull();
    expect(shelfGoalPace({ finished: 2, total: 5 }, "2026-12-23", today)).toBeNull();
    expect(shelfGoalPace({ finished: 5, total: 5 }, "2027-03-20", today)).toBeNull();
  });
});

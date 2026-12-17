import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { CONFETTI_COUNT, DEFAULT_FINISH_MOMENT, FINISH_MOMENTS, FINISH_MOMENT_HINTS, FINISH_MOMENT_LABELS, confettiPieces, parseFinishMoment, playsFinishMoment, stampDate } from "./finish-moment";

const change = { style: "stamp" as const, was: "reading", now: "finished", finishedOn: "2026-12-17", today: "2026-12-17", issue: false };

describe("the finish moment", () => {
  it("is a stamp unless you pick confetti or nothing", () => {
    expect(DEFAULT_FINISH_MOMENT).toBe("stamp");
    expect(parseFinishMoment("confetti")).toBe("confetti");
    expect(parseFinishMoment("none")).toBe("none");
    expect(parseFinishMoment("fireworks")).toBe("stamp");
    expect(parseFinishMoment(null)).toBe("stamp");
  });

  it("plays when a book on screen is finished today", () => {
    expect(playsFinishMoment(change)).toBe(true);
    expect(playsFinishMoment({ ...change, style: "confetti", was: "want_to_read" })).toBe(true);
    // The database dates a finish in UTC: late in the evening that is already tomorrow.
    expect(playsFinishMoment({ ...change, finishedOn: "2026-12-18" })).toBe(true);
    expect(playsFinishMoment({ ...change, finishedOn: "2026-12-16" })).toBe(true);
  });

  it("stays quiet when you chose nothing, for a single issue, and for a book read before", () => {
    expect(playsFinishMoment({ ...change, style: "none" })).toBe(false);
    expect(playsFinishMoment({ ...change, issue: true })).toBe(false);
    expect(playsFinishMoment({ ...change, finishedOn: "2026-12-01" })).toBe(false);
    expect(playsFinishMoment({ ...change, finishedOn: "2026-12-15" })).toBe(false);
    expect(playsFinishMoment({ ...change, finishedOn: null })).toBe(false);
    expect(playsFinishMoment({ ...change, finishedOn: "soon" })).toBe(false);
  });

  it("stays quiet for a book that was already finished, isn't finished, or wasn't on your shelf", () => {
    expect(playsFinishMoment({ ...change, was: "finished" })).toBe(false);
    expect(playsFinishMoment({ ...change, now: "reading" })).toBe(false);
    expect(playsFinishMoment({ ...change, was: null })).toBe(false);
  });

  it("prints the day on the stamp", () => {
    expect(stampDate("2026-12-17")).toBe("DEC 17, 2026");
    expect(stampDate("2027-01-03")).toBe("JAN 3, 2027");
    expect(stampDate("2026-13-01")).toBe("");
    expect(stampDate("yesterday")).toBe("");
  });

  it("throws the same confetti every time, across the whole width", () => {
    const pieces = confettiPieces();
    expect(pieces).toHaveLength(CONFETTI_COUNT);
    expect(confettiPieces()).toEqual(pieces);
    expect(Math.min(...pieces.map((p) => p.left))).toBeLessThan(10);
    expect(Math.max(...pieces.map((p) => p.left))).toBeGreaterThan(90);
    // The iPhone app draws the same shower (ios/AuroraTests/FinishMomentTests.swift pins these too).
    expect(pieces[0]).toEqual({ left: 1.2, delayMs: 452, durationMs: 2104, drift: 10, turn: 26, size: 9, tone: 0 });
    expect(pieces[35]).toEqual({ left: 98.8, delayMs: 163, durationMs: 2071, drift: -35, turn: 259, size: 6, tone: 3 });
    for (const p of pieces) {
      expect(p.left).toBeGreaterThanOrEqual(0);
      expect(p.left).toBeLessThanOrEqual(100);
      expect(p.durationMs).toBeGreaterThanOrEqual(1600);
      expect(p.delayMs + p.durationMs).toBeLessThanOrEqual(2900);
      expect(p.tone).toBeLessThan(4);
    }
  });
});

describe("the same rules everywhere", () => {
  it("has the choices in the migration and the iPhone app", () => {
    const sql = readFileSync(join(process.cwd(), "supabase/migrations/20270221000100_finish_moment.sql"), "utf8");
    expect(sql).toContain(`default '${DEFAULT_FINISH_MOMENT}'`);
    expect(sql).toContain(`finish_moment in (${FINISH_MOMENTS.map((m) => `'${m}'`).join(", ")})`);
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/FinishMoment.swift"), "utf8");
    // Swift spells "none" as `nothing`, because `.none` already means a missing value there.
    expect(swift).toContain(`case ${FINISH_MOMENTS.map((m) => (m === "none" ? 'nothing = "none"' : m)).join(", ")}`);
    for (const m of FINISH_MOMENTS) {
      expect(swift).toContain(`"${FINISH_MOMENT_LABELS[m]}"`);
      expect(swift).toContain(`"${FINISH_MOMENT_HINTS[m]}"`);
    }
  });
});

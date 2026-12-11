import { describe, expect, it } from "vitest";
import { isCheer, isReadingNow, readingFor, tallyCheers } from "./social";

const now = new Date("2026-12-10T20:00:00Z");

describe("reading now", () => {
  it("is fresh for five minutes after a heartbeat", () => {
    expect(isReadingNow("2026-12-10T19:58:00Z", now)).toBe(true);
    expect(isReadingNow("2026-12-10T19:55:00Z", now)).toBe(true);
    expect(isReadingNow("2026-12-10T19:54:59Z", now)).toBe(false);
    expect(isReadingNow("not a date", now)).toBe(false);
  });

  it("describes how long the sitting has gone on", () => {
    expect(readingFor("2026-12-10T19:59:50Z", now)).toBe("just started");
    expect(readingFor("2026-12-10T19:48:00Z", now)).toBe("for 12 min");
    expect(readingFor("2026-12-10T18:00:00Z", now)).toBe("for 2 h");
    expect(readingFor("2026-12-10T18:35:00Z", now)).toBe("for 1 h 25 min");
  });
});

describe("cheers", () => {
  it("tallies each kind and marks the viewer's own", () => {
    const rows = [
      { emoji: "party", from_user: "a" },
      { emoji: "party", from_user: "b" },
      { emoji: "clap", from_user: "b" },
      { emoji: "heart", from_user: "a" },
    ];
    expect(tallyCheers(rows, "a")).toEqual([
      { cheer: "clap", count: 1, mine: false },
      { cheer: "fire", count: 0, mine: false },
      { cheer: "party", count: 2, mine: true },
    ]);
    expect(isCheer("fire")).toBe(true);
    expect(isCheer("heart")).toBe(false);
  });
});

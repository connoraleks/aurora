import { describe, expect, it } from "vitest";
import { cheerNames, cheerPlace, groupCheers, isCheer, isReadingNow, loggedAgo, presenceCaption, readingFor, tallyCheers } from "./social";

const now = new Date("2026-12-10T20:00:00Z");

describe("reading now", () => {
  it("is fresh for five minutes after a heartbeat", () => {
    expect(isReadingNow("2026-12-10T19:58:00Z", now)).toBe(true);
    expect(isReadingNow("2026-12-10T19:55:00Z", now)).toBe(true);
    expect(isReadingNow("2026-12-10T19:54:59Z", now)).toBe(false);
    expect(isReadingNow("not a date", now)).toBe(false);
  });

  it("is fresh for fifteen minutes after a progress log", () => {
    expect(isReadingNow("2026-12-10T19:50:00Z", now, "log")).toBe(true);
    expect(isReadingNow("2026-12-10T19:45:00Z", now, "log")).toBe(true);
    expect(isReadingNow("2026-12-10T19:44:59Z", now, "log")).toBe(false);
    // The reader's heartbeat keeps its five minutes.
    expect(isReadingNow("2026-12-10T19:50:00Z", now, "reader")).toBe(false);
  });

  it("says when a log was made, not how long", () => {
    expect(loggedAgo("2026-12-10T19:59:30Z", now)).toBe("logged just now");
    expect(loggedAgo("2026-12-10T19:56:00Z", now)).toBe("logged 4m ago");
    const row = { started_at: "2026-12-10T19:48:00Z", updated_at: "2026-12-10T19:56:00Z" };
    expect(presenceCaption({ ...row, via: "log" }, now)).toBe("logged 4m ago");
    expect(presenceCaption({ ...row, via: "reader" }, now)).toBe("for 12 min");
    expect(presenceCaption(row, now)).toBe("for 12 min");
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

describe("cheers you received", () => {
  const gavin = { id: "g", display_name: "Gavin" };
  const ana = { id: "a", display_name: "Ana" };
  const cheer = (
    emoji: string,
    from: typeof gavin | null,
    at: string,
    event: number | null,
    achievement: number | null = null,
  ) => ({
    emoji,
    created_at: at,
    from,
    event: event == null ? null : { id: event },
    achievement: achievement == null ? null : { id: achievement },
  });

  it("groups by what was cheered, newest first, each person once", () => {
    const groups = groupCheers([
      cheer("clap", gavin, "2026-12-10T10:00:00Z", 1),
      cheer("party", ana, "2026-12-12T10:00:00Z", 1),
      cheer("fire", gavin, "2026-12-11T10:00:00Z", 1),
      cheer("party", gavin, "2026-12-13T10:00:00Z", null, 7),
    ]);
    expect(groups.map((g) => g.key)).toEqual(["a:7", "e:1"]);
    expect(groups[1].people.map((p) => p.display_name)).toEqual(["Ana", "Gavin"]);
    expect(groups[1].emojis).toEqual(["clap", "fire", "party"]);
    expect(groups[1].latest.created_at).toBe("2026-12-12T10:00:00Z");
  });

  it("groups cheers on a review by its copy", () => {
    const onReview = (emoji: string, from: typeof gavin, at: string) => ({ ...cheer(emoji, from, at, null), copy: { id: "copy1" } });
    const groups = groupCheers([onReview("clap", gavin, "2026-12-10T10:00:00Z"), onReview("fire", ana, "2026-12-11T10:00:00Z"), cheer("party", gavin, "2026-12-09T10:00:00Z", 1)]);
    expect(groups.map((g) => g.key)).toEqual(["r:copy1", "e:1"]);
    expect(groups[0].people.map((p) => p.display_name)).toEqual(["Ana", "Gavin"]);
  });

  it("skips cheers from people you can't see and unknown kinds", () => {
    expect(
      groupCheers([cheer("party", null, "2026-12-10T10:00:00Z", 1), cheer("heart", gavin, "2026-12-10T10:00:00Z", 2)]),
    ).toEqual([]);
  });

  it("names a few people, then counts the rest", () => {
    expect(cheerNames(["Gavin"])).toBe("Gavin");
    expect(cheerNames(["Gavin", "Ana"])).toBe("Gavin and Ana");
    expect(cheerNames(["Gavin", "Ana", "Leo"])).toBe("Gavin, Ana and Leo");
    expect(cheerNames(["Gavin", "Ana", "Leo", "Mo"])).toBe("Gavin, Ana and 2 others");
  });

  it("says where you were when they cheered, except for a finish or a stamp", () => {
    const book = { id: "b", title: "Dune" };
    expect(cheerPlace({ event: { percent: 75.14, book } })).toBe("at 75%");
    expect(cheerPlace({ event: { percent: 100, book } })).toBeNull();
    expect(cheerPlace({ event: null })).toBeNull();
  });
});

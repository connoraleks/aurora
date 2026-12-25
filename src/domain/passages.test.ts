import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { buildThreads } from "./discussion";
import { aboutChoices, arrangeDiscussion, opensText, pagesSpot, pagesText, passagePlace, passageReaction, percentSpot, PASSAGE_REACTIONS, type Passage } from "./passages";

const chapters = [
  { index: 0, title: "1. The Lamp", startPercent: 0, endPercent: 20 },
  { index: 1, title: "2. The Glass", startPercent: 20, endPercent: 40 },
  { index: 2, title: "3. Weather", startPercent: 40, endPercent: 55 },
];
const passage = (id: string, anchor: number, over: Partial<Passage> = {}): Passage => ({
  id,
  kind: "text",
  quote: "The quiet was worse than the noise.",
  label: "3. Weather",
  from_percent: anchor,
  anchor_percent: anchor,
  created_at: "2026-12-25T00:00:00Z",
  comment_count: 0,
  reactions: [{ kind: "wow", count: 1, mine: false }],
  ...over,
});
const comment = (id: string, anchor: number, over: object = {}) => ({
  id,
  parent_id: null as string | null,
  passage_id: null as string | null,
  anchor_percent: anchor,
  created_at: `2026-12-25T00:00:0${id.length}Z`,
  deleted_at: null as string | null,
  ...over,
});

describe("what a passage is called", () => {
  it("counts pages in the viewer's own copy", () => {
    const { from, to } = pagesSpot(112, 112, 270, []);
    expect(pagesText(from, to, 270)).toBe("Page 112");
    expect(pagesText(from, to, 540)).toBe("Pages 223 to 224");
    expect(pagesText(from, to, null)).toBe("41%");
    const two = pagesSpot(109, 108, 270, []);
    expect(pagesText(two.from, two.to, 270)).toBe("Pages 108 to 109");
    expect(pagesText(41.2, 41.2, 270)).toBe("Page 111");
    expect(pagesText(0, 0.1, 270)).toBe("Page 1");
  });

  it("names a chapter by its title and audio by its percent", () => {
    const at = { from_percent: 40, anchor_percent: 41.3 };
    expect(passagePlace({ kind: "chapter", label: "3. Weather", ...at }, 270)).toBe("3. Weather");
    expect(passagePlace({ kind: "chapter", label: null, ...at }, null)).toBe("41%");
    expect(passagePlace({ kind: "audio", label: "3. Weather", ...at }, 270)).toBe("Heard at 41%");
  });
});

describe("arrangeDiscussion", () => {
  it("keeps the threads about a passage together, in book order with the rest", () => {
    const threads = buildThreads([
      comment("early", 10),
      comment("b", 41, { passage_id: "p1" }),
      comment("aa", 44, { passage_id: "p1" }),
      comment("re", 41, { passage_id: "p1", parent_id: "b" }),
      comment("late", 60),
    ]);
    const items = arrangeDiscussion(threads, [passage("p1", 41), passage("p0", 30)]);
    expect(items.map((i) => [i.passage?.id ?? null, i.threads.map((t) => t.comment.id)])).toEqual([
      [null, ["early"]],
      ["p0", []],
      ["p1", ["b", "aa"]],
      [null, ["late"]],
    ]);
    expect(items[2].threads[0].replies.map((r) => r.id)).toEqual(["re"]);
  });

  it("drops a passage with nothing left, and shows a comment whose passage didn't load", () => {
    const threads = buildThreads([comment("x", 41, { passage_id: "gone" }), comment("y", 42, { passage_id: "p1", deleted_at: "2026-12-25T01:00:00Z" })]);
    const items = arrangeDiscussion(threads, [passage("p1", 42, { reactions: [] })]);
    expect(items).toHaveLength(1);
    expect(items[0].passage).toBeNull();
  });
});

describe("what a new comment is about", () => {
  it("starts where the writer is, then pages, then chapters reached", () => {
    const choices = aboutChoices(chapters, 41.48, 270);
    expect(choices.map((c) => c.label)).toEqual(["Page 112, where I am", "A page or pages", "3. Weather", "2. The Glass", "1. The Lamp"]);
    expect(choices[0].spot).toEqual({ kind: "pages", from: 41.11, to: 41.48, label: "3. Weather" });
    expect(choices[2].spot).toEqual({ kind: "chapter", from: 40, to: 55, label: "3. Weather" });
  });

  it("is never locked before the writer's own place", () => {
    const [here] = aboutChoices([], 41.6, 100);
    expect(here.label).toBe("Page 42, where I am");
    expect(aboutChoices([], 41.4, 100)[0].spot).toMatchObject({ from: 40, to: 41.4 });
  });

  it("uses percents without a page count, and the whole book at either end", () => {
    expect(aboutChoices([], 41.48, null).map((c) => [c.key, c.label])).toEqual([
      ["here", "41%, where I am"],
      ["percent", "Another place"],
    ]);
    expect(aboutChoices([], 0, 270)[0]).toMatchObject({ label: "The start", spot: { kind: "book", to: 0 } });
    expect(aboutChoices(chapters, 100, 270)[0]).toMatchObject({ label: "The whole book", spot: { kind: "book", to: 100 } });
  });

  it("only names a chapter the reader has reached", () => {
    expect(percentSpot(80, chapters).label).toBeNull();
    expect(percentSpot(50, chapters).label).toBe("3. Weather");
  });

  it("says when it opens, rounding up", () => {
    expect(opensText({ kind: "pages", to: 41.01 })).toBe("Opens for each person at 42%.");
    expect(opensText({ kind: "chapter", to: 55 })).toBe("Opens for each person once they finish this chapter.");
    expect(opensText({ kind: "book", to: 0 })).toBe("Everyone in the club can read this.");
    expect(opensText({ kind: "book", to: 100 })).toBe("Opens for each person once they finish the book.");
  });
});

it("knows every reaction once, and not one from a newer app", () => {
  expect(new Set(PASSAGE_REACTIONS.map((r) => r.emoji)).size).toBe(PASSAGE_REACTIONS.length);
  expect(passageReaction("wow")?.emoji).toBe("😮");
  expect(passageReaction("newer")).toBeNull();
});

it("offers the same reactions, in the same order, on the iPhone and in the database", () => {
  const swift = readFileSync("ios/Aurora/Domain/Passages.swift", "utf8");
  const onIPhone = [...swift.matchAll(/PassageReaction\(kind: "(\w+)", emoji: "([^"]+)", label: "([^"]+)"\)/g)].map(([, kind, emoji, label]) => ({ kind, emoji, label }));
  expect(onIPhone).toEqual(PASSAGE_REACTIONS.map(({ kind, emoji, label }) => ({ kind, emoji, label })));
  const sql = readFileSync("supabase/migrations/20270325000600_passages.sql", "utf8");
  const check = sql.match(/constraint passage_reactions_kind check \(kind in \(([^)]+)\)/)![1];
  expect([...check.matchAll(/'(\w+)'/g)].map((m) => m[1]).sort()).toEqual(PASSAGE_REACTIONS.map((r) => r.kind).sort());
});

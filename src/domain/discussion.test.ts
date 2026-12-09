import { describe, expect, it } from "vitest";
import { anchorText, buildThreads } from "./discussion";

const c = (id: string, parent: string | null, anchor: number, at: string, deleted = false) => ({
  id,
  parent_id: parent,
  anchor_percent: anchor,
  created_at: `2026-12-0${at}T00:00:00Z`,
  deleted_at: deleted ? "2026-12-09T00:00:00Z" : null,
});

describe("buildThreads", () => {
  it("nests replies (and replies to replies) under their root", () => {
    const threads = buildThreads([c("a", null, 10, "1"), c("b", null, 5, "2"), c("a1", "a", 20, "3"), c("a2", "a1", 30, "4")]);
    expect(threads.map((t) => t.comment.id)).toEqual(["b", "a"]);
    expect(threads[1].replies.map((r) => r.id)).toEqual(["a1", "a2"]);
  });

  it("keeps replies whose parent is invisible, and drops deleted leaves", () => {
    const threads = buildThreads([c("r", "gone", 40, "1"), c("d", null, 1, "2", true), c("e", null, 2, "3", true), c("e1", "e", 3, "4")]);
    expect(threads.map((t) => [t.comment.id, t.orphan])).toEqual([
      ["e", false],
      ["r", true],
    ]);
  });
});

it("describes anchors", () => {
  expect(anchorText(0, null)).toBe("Start");
  expect(anchorText(34.6, "Ch. 12")).toBe("Ch. 12 · 34%");
  expect(anchorText(100, null)).toBe("The end");
});

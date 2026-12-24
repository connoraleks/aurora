import { describe, expect, it } from "vitest";
import { anchorChip, anchorText, buildThreads, chapterChoices, isNewComment, postProblem, tallyReactions, unlockedMessage } from "./discussion";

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

it("shows the chapter alone on a comment's chip when it has one", () => {
  expect(anchorChip(34.6, "Chapter 12")).toBe("Chapter 12");
  expect(anchorChip(34.6, null)).toBe("34%");
  expect(anchorChip(0, " ")).toBe("Start");
});

describe("chapterChoices", () => {
  const chapters = [
    { index: 0, title: "Prologue", startPercent: 0, endPercent: 4.2 },
    { index: 1, title: "Chapter 1", startPercent: 4.2, endPercent: 30 },
    { index: 2, title: "Chapter 2", startPercent: 30, endPercent: 61.5 },
    { index: 3, title: "Chapter 3", startPercent: 61.5, endPercent: 100 },
  ];

  it("offers the chapters reached, starting on the one you are in", () => {
    const { choices, selected } = chapterChoices(chapters, 45);
    expect(choices.map((c) => c.title)).toEqual(["Prologue", "Chapter 1", "Chapter 2"]);
    expect(choices[selected]).toEqual({ title: "Chapter 2", anchor: 62, current: true });
    expect(choices[0].anchor).toBe(5);
  });

  it("keeps a reply at or after its parent's chapter, starting there", () => {
    const { choices, selected } = chapterChoices(chapters, 45, 30);
    expect(choices.map((c) => c.title)).toEqual(["Chapter 1", "Chapter 2"]);
    expect(selected).toBe(0);
  });

  it("marks nothing as current once the book is finished, and has nothing without chapters", () => {
    expect(chapterChoices(chapters, 100).choices.some((c) => c.current)).toBe(false);
    expect(chapterChoices([], 45)).toEqual({ choices: [], selected: -1 });
  });
});

describe("new markers", () => {
  const comment = (author: string, anchor: number, at: string) => ({ author_id: author, anchor_percent: anchor, created_at: at, deleted_at: null });
  const news = { newSince: "2026-12-10T12:00:00Z", unlockedFrom: 40 };

  it("marks comments posted since the last visit, or unlocked by reading since", () => {
    expect(isNewComment(comment("ana", 10, "2026-12-10T13:00:00Z"), news, "me")).toBe(true);
    expect(isNewComment(comment("ana", 55, "2026-12-01T00:00:00Z"), news, "me")).toBe(true);
    expect(isNewComment(comment("ana", 10, "2026-12-01T00:00:00Z"), news, "me")).toBe(false);
  });

  it("never marks your own comments, and marks nothing on a first visit", () => {
    expect(isNewComment(comment("me", 55, "2026-12-10T13:00:00Z"), news, "me")).toBe(false);
    expect(isNewComment(comment("ana", 55, "2026-12-10T13:00:00Z"), { newSince: null, unlockedFrom: null }, "me")).toBe(false);
  });

  it("counts what your reading unlocked", () => {
    const list = [comment("ana", 55, "2026-12-01T00:00:00Z"), comment("ben", 41, "2026-12-01T00:00:00Z"), comment("me", 60, "2026-12-01T00:00:00Z")];
    expect(unlockedMessage(list, news, "me")).toBe("2 comments unlocked since you were last here");
    expect(unlockedMessage(list.slice(0, 1), news, "me")).toBe("1 comment unlocked since you were last here");
    expect(unlockedMessage(list, { newSince: null, unlockedFrom: null }, "me")).toBeNull();
    expect(unlockedMessage(list, { newSince: null, unlockedFrom: 90 }, "me")).toBeNull();
  });
});

it("tallies reactions in a fixed order", () => {
  const tally = tallyReactions(
    [
      { kind: "laugh", user_id: "ana" },
      { kind: "love", user_id: "me" },
      { kind: "love", user_id: "ana" },
      { kind: "nope", user_id: "ana" },
    ],
    "me",
  );
  expect(tally).toEqual([
    { kind: "love", count: 2, mine: true },
    { kind: "laugh", count: 1, mine: false },
    { kind: "same", count: 0, mine: false },
    { kind: "wow", count: 0, mine: false },
  ]);
});

/** Same cases as testAFailedPostAsksAboutTheClubOnlyWhenTheClubRefusedIt on iPhone. */
describe("postProblem", () => {
  it("asks about the club only when the club refused the comment", () => {
    expect(postProblem("42501")).toBe("Couldn't post that. Are you still in this club?");
    expect(postProblem("23503")).toBe("Couldn't post that. Try again.");
    expect(postProblem("")).toBe("Couldn't post that. Try again.");
    expect(postProblem(undefined)).toBe("Couldn't post that. Try again.");
  });
});

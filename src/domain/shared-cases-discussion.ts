import { chapterChoices, anchorChip, anchorText, buildThreads, isNewComment, postProblem, REACTION_LABELS, REACTIONS, tallyReactions, unlockedMessage, type ChapterSpan, type ThreadComment } from "./discussion";
import { CLUB_FINISH_NOTE, fastestFinish, type FinishTime } from "./finish-times";
import { aboutChoices, arrangeDiscussion, opensText, pagesSpot, PASSAGE_REACTIONS, passagePlace, percentSpot, type Passage, type Spot } from "./passages";
import { ask, type SharedCases } from "./shared-cases-ask";
import { effectivePosition, lockedMessage } from "./spoilers";

// A club's discussion of its book: how it's arranged, what opens when, and what a comment can be
// about (shared-cases.ts says what these are for).

const AT = "2027-01-02T10:00:00+00:00";
const LATER = "2027-01-03T10:00:00.5+00:00";
const LATEST = "2027-01-03T10:00:00.51+00:00";

interface Said extends ThreadComment {
  author_id: string | null;
  passage_id: string | null;
  body: string;
}

const said = (id: string, anchor_percent = 10, more: Partial<Said> = {}): Said => ({
  id,
  parent_id: null,
  passage_id: null,
  author_id: "ana",
  body: id,
  anchor_percent,
  created_at: AT,
  deleted_at: null,
  ...more,
});

const passage = (id: string, anchor_percent: number, more: Partial<Passage> = {}): Passage => ({
  id,
  kind: "pages",
  quote: null,
  label: null,
  from_percent: anchor_percent,
  anchor_percent,
  created_at: AT,
  comment_count: 0,
  reactions: [],
  ...more,
});

const DISCUSSIONS: { comments: Said[]; passages: Passage[] }[] = [
  { comments: [], passages: [] },
  // A reply to a reply goes under the first, by time; the page is in book order.
  {
    comments: [
      said("late", 80),
      said("first", 10),
      said("second", 10, { created_at: LATER }),
      said("answer to answer", 12, { parent_id: "answer", created_at: LATEST }),
      said("answer", 11, { parent_id: "first", created_at: LATER }),
    ],
    passages: [],
  },
  // What they answered isn't yours to see.
  { comments: [said("alone", 20, { parent_id: "hidden" }), said("under it", 20, { parent_id: "alone" })], passages: [] },
  {
    comments: [
      said("gone", 5, { deleted_at: LATER }),
      said("gone but answered", 6, { deleted_at: LATER }),
      said("an answer", 6, { parent_id: "gone but answered" }),
      said("gone, and so is the answer", 7, { deleted_at: LATER }),
      said("gone answer", 7, { parent_id: "gone, and so is the answer", deleted_at: LATER }),
    ],
    passages: [],
  },
  // Should two ever answer each other, nothing hangs.
  { comments: [said("a", 1, { parent_id: "b" }), said("b", 1, { parent_id: "a" })], passages: [] },
  {
    comments: [
      said("on its own", 30),
      said("newer about the page", 31, { passage_id: "page", created_at: LATER }),
      said("about the page", 31, { passage_id: "page" }),
      said("answer there", 31, { passage_id: "page", parent_id: "about the page", created_at: LATEST }),
      said("about one that's missing", 29, { passage_id: "nobody knows" }),
      said("took it back", 40, { passage_id: "empty", deleted_at: LATER }),
    ],
    passages: [
      passage("empty", 40),
      passage("only an emoji", 30, { created_at: LATER, reactions: [{ kind: "love", count: 2, mine: false }] }),
      passage("page", 31),
    ],
  },
];

const CHAPTERS: ChapterSpan[] = [
  { index: 0, title: "Chapter 1", startPercent: 0, endPercent: 12.4 },
  { index: 1, title: "The Tide", startPercent: 12.4, endPercent: 50 },
  { index: 2, title: "Chapter 3", startPercent: 50, endPercent: 98.2 },
];

const NEWS = [
  { newSince: null, unlockedFrom: null },
  { newSince: AT, unlockedFrom: null },
  { newSince: null, unlockedFrom: 10 },
  { newSince: LATER, unlockedFrom: 9.99 },
];
const TOLD = [said("old"), said("new", 11, { created_at: LATER }), said("yours", 90, { author_id: "me", created_at: LATEST }), said("gone", 90, { deleted_at: LATEST, created_at: LATEST }), said("nobody's", 10, { author_id: null })];

const PLACES: Pick<Passage, "kind" | "label" | "from_percent" | "anchor_percent">[] = [
  { kind: "chapter", label: "The Tide", from_percent: 12.4, anchor_percent: 50 },
  { kind: "chapter", label: null, from_percent: 12.4, anchor_percent: 50 },
  { kind: "audio", label: "The Tide", from_percent: 20, anchor_percent: 21.9 },
  { kind: "pages", label: "The Tide", from_percent: 22.77, anchor_percent: 23.27 },
  { kind: "pages", label: null, from_percent: 22.77, anchor_percent: 24.5 },
  { kind: "pages", label: null, from_percent: 0, anchor_percent: 0.1 },
  { kind: "pages", label: null, from_percent: 40, anchor_percent: 40 },
  { kind: "pages", label: null, from_percent: 99.9, anchor_percent: 100 },
];

const time = (user_id: string, display_name: string, days: number | null, place: number | null, format: FinishTime["format"] = null) =>
  ({ user_id, username: user_id, display_name, avatar_url: null, format, place, days }) as FinishTime;

export const DISCUSSION_CASES: Record<string, SharedCases> = {
  "discussion-items": ask("src/domain/passages.ts", DISCUSSIONS, ({ comments, passages }) =>
    arrangeDiscussion(buildThreads(comments), passages).map(({ passage, threads }) => ({
      passage: passage?.id ?? null,
      threads: threads.map((t) => ({ comment: t.comment.id, replies: t.replies.map((r) => r.id), orphan: t.orphan })),
    })),
  ),

  "discussion-chip": ask(
    "src/domain/discussion.ts",
    [0, 0.4, 42.99, 99.99, 100].flatMap((percent) => [null, "  ", " The Tide "].map((label) => ({ percent, label }))),
    ({ percent, label }) => ({ chip: anchorChip(percent, label), place: anchorText(percent, null) }),
  ),

  "discussion-chapters": ask(
    "src/domain/discussion.ts",
    [0, 12.4, 43, 98.5, 100].flatMap((percent) => [0, 12.5, 50, 99.2].map((floor) => ({ percent, floor, chapters: CHAPTERS }))).concat({ percent: 40, floor: 0, chapters: [] }),
    ({ chapters, percent, floor }) => chapterChoices(chapters, percent, floor),
  ),

  "discussion-news": ask(
    "src/domain/discussion.ts",
    NEWS.map((news) => ({ news, comments: TOLD })),
    ({ news, comments }) => ({ unlocked: unlockedMessage(comments, news, "me"), fresh: comments.filter((c) => isNewComment(c, news, "me")).map((c) => c.id) }),
  ),

  "discussion-reactions": ask(
    "src/domain/discussion.ts",
    [
      [],
      [
        { kind: "same", user_id: "ana" },
        { kind: "love", user_id: "me" },
        { kind: "same", user_id: "me" },
        { kind: "cheer", user_id: "ana" },
      ],
    ],
    (given) => tallyReactions(given, "me"),
  ),

  "discussion-words": ask("src/domain/discussion.ts", [...REACTIONS], (kind) => REACTION_LABELS[kind]),

  "discussion-problem": ask("src/domain/discussion.ts", ["42501", "XX000", null], postProblem),

  "discussion-locked": ask(
    "src/domain/spoilers.ts",
    [0, 1, 4].flatMap((count) => [null, 50.01, 51].map((next) => ({ count, next }))),
    ({ count, next }) => lockedMessage(count, next),
  ),

  "discussion-position": ask(
    "src/domain/spoilers.ts",
    [
      { percent: 42.5, finished: false, spoilerShield: true },
      { percent: 42.5, finished: false, spoilerShield: false },
      { percent: 42.5, finished: true, spoilerShield: true },
    ],
    effectivePosition,
  ),

  "passage-emoji": ask("src/domain/passages.ts", PASSAGE_REACTIONS.map((r) => r.kind), (kind) => {
    const { emoji, label } = PASSAGE_REACTIONS.find((r) => r.kind === kind)!;
    return { emoji, label };
  }),

  "passage-place": ask(
    "src/domain/passages.ts",
    PLACES.flatMap((passage) => [null, 400, 1].map((pages) => ({ passage, pages }))),
    ({ passage, pages }) => passagePlace(passage, pages),
  ),

  "passage-spots": ask(
    "src/domain/passages.ts",
    [
      { first: 1, last: 1, pages: 400 },
      { first: 50, last: 52, pages: 400 },
      { first: 52, last: 50, pages: 400 },
      { first: 400, last: 400, pages: 400 },
      { first: 199, last: 201, pages: 333 },
      { first: 1, last: 1, pages: 1 },
    ],
    ({ first, last, pages }) => pagesSpot(first, last, pages, CHAPTERS),
  ),

  "passage-percents": ask("src/domain/passages.ts", [0, 0.5, 12.4, 12.41, 50, 99, 100], (percent) => percentSpot(percent, CHAPTERS)),

  "passage-about": ask(
    "src/domain/passages.ts",
    [0, 0.1, 12.4, 12.6, 43.5, 98.2, 99.9, 100].flatMap((percent) => [null, 400].map((pages) => ({ percent, pages, chapters: CHAPTERS }))).concat({ percent: 43.5, pages: 400, chapters: [] }),
    ({ percent, pages, chapters }) => aboutChoices(chapters, percent, pages),
  ),

  "passage-opens": ask(
    "src/domain/passages.ts",
    (["pages", "chapter", "book"] as Spot["kind"][]).flatMap((kind) => [0, 40.01, 41, 100].map((to) => ({ kind, to }))),
    opensText,
  ),

  "finish-fastest": ask(
    "src/domain/finish-times.ts",
    [
      [],
      [time("ana", "Ana Reyes", 4, 1)],
      [time("ana", "Ana Reyes", 4, 1, "audiobook"), time("me", "Sam", 9, 2)],
      [time("me", "Sam", 1, 1), time("ana", "Ana Reyes", 9, 2)],
      [time("ana", "Ana Reyes", 4, 1, "ebook"), time("me", "Sam", 4, 1, "ebook"), time("leo", "Leo", 5, 3)],
      [time("ana", "Ana Reyes", 4, 1), time("leo", "Leo", 4, 1), time("mara", "Mara", 4, 1), time("me", "Sam", null, null)],
      [time("ana", "Ana Reyes", 4, 1), time("leo", "Leo", 4, 1), time("mara", "Mara", 4, 1), time("me", "Sam", 4, 1)],
    ],
    (times) => fastestFinish(times, "me"),
  ),

  "finish-club-note": ask("src/domain/finish-times.ts", [null], () => CLUB_FINISH_NOTE),
};

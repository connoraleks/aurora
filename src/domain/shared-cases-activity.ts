import { collapseFriendActivity, collapseQuoteSaves, gainLabel, quoteFeedVerb, withoutCardFinishes, type FeedEvent, type QuoteSave } from "./friend-feed";
import { noteTime } from "./note-time";
import { replyError, replyLabel, reviewPart, reviewVerb } from "./reviews";
import { ask, type SharedCases } from "./shared-cases-ask";
import { cheerNames, cheerPlace, groupCheers, tallyCheers, type ReceivedCheer } from "./social";

// Friends' activity: which line of the feed a day of reading is, what a cheer was for, and how a
// review is spoken of (shared-cases.ts says what these are for).

type Log = [user: string | null, book: string | null, percent: number, at: string];
const event = ([user, book, percent, created_at]: Log, id: number): FeedEvent => ({ id, percent, created_at, user: user ? { id: user } : null, book: book ? { id: book } : null });

/** Newest first, as they are asked for. */
const LOGS: { logs: Log[]; zone?: string; limit?: number }[] = [
  { logs: [] },
  // One evening is one line, with what came to it since the day before.
  {
    logs: [
      ["ana", "salt", 74, "2026-12-30T22:10:00.5+00:00"],
      ["ana", "salt", 76, "2026-12-30T22:00:00+00:00"],
      ["leo", "salt", 12.4, "2026-12-30T21:00:00+00:00"],
      ["ana", "emma", 5, "2026-12-30T20:00:00+00:00"],
      ["ana", "salt", 66, "2026-12-30T19:00:00+00:00"],
      ["ana", "salt", 60.5, "2026-12-29T19:00:00+00:00"],
      ["ana", "salt", 41, "2026-12-28T19:00:00+00:00"],
    ],
  },
  // A day ends at the viewer's own midnight: 7 PM in New York is no new day, and midnight there is.
  ...["America/New_York", "UTC", "Asia/Tokyo"].map((zone) => ({
    zone,
    logs: [
      ["ana", "salt", 40, "2026-12-31T05:10:00+00:00"],
      ["ana", "salt", 35, "2026-12-31T04:50:00.123456+00:00"],
      ["ana", "salt", 30, "2026-12-31T00:20:00+00:00"],
      ["ana", "salt", 25, "2026-12-30T23:40:00+00:00"],
      ["ana", "salt", 10, "2026-12-30T04:59:00+00:00"],
    ] satisfies Log[],
  })),
  // Back, nowhere, and hardly on.
  { logs: [["ana", "salt", 50, "2026-12-30T10:00:00Z"], ["ana", "salt", 55, "2026-12-29T10:00:00Z"]] },
  { logs: [["ana", "salt", 50, "2026-12-30T10:00:00Z"], ["ana", "salt", 50, "2026-12-29T10:00:00Z"]] },
  { logs: [["ana", "salt", 50.9, "2026-12-30T10:00:00Z"], ["ana", "salt", 50, "2026-12-29T10:00:00Z"]] },
  { logs: [["ana", "salt", 51, "2026-12-30T10:00:00Z"], ["ana", "salt", 50, "2026-12-29T10:00:00Z"]] },
  // Finished with hardly anything left, and said again the day after.
  { logs: [["ana", "salt", 100, "2026-12-30T10:00:00Z"], ["ana", "salt", 99.5, "2026-12-29T10:00:00Z"]] },
  { logs: [["ana", "salt", 100, "2026-12-30T10:00:00Z"], ["ana", "salt", 100, "2026-12-29T10:00:00Z"]] },
  { logs: [["ana", "salt", 100, "2026-12-30T10:00:00Z"]] },
  // Somebody or a book you may not see.
  { logs: [[null, "salt", 10, "2026-12-30T10:00:00Z"], ["ana", null, 10, "2026-12-30T09:00:00Z"], ["ana", "salt", 10, "2026-12-30T08:00:00Z"]] },
  { logs: Array.from({ length: 5 }, (_, i): Log => ["ana", `book ${i}`, 10 + i, `2026-12-30T0${9 - i}:00:00Z`]), limit: 3 },
];

const SAVES: { saves: [user: string | null, book: string | null, at: string][]; zone?: string; limit?: number }[] = [
  { saves: [] },
  {
    saves: [
      ["ana", "salt", "2026-12-30T22:00:00Z"],
      ["leo", "salt", "2026-12-30T21:00:00Z"],
      ["ana", "salt", "2026-12-30T20:00:00Z"],
      [null, "salt", "2026-12-30T19:00:00Z"],
      ["ana", "emma", "2026-12-30T18:00:00Z"],
      ["ana", "salt", "2026-12-29T20:00:00Z"],
    ],
  },
  ...["America/New_York", "UTC"].map((zone) => ({ zone, saves: [["ana", "salt", "2026-12-31T00:20:00Z"], ["ana", "salt", "2026-12-30T23:40:00Z"]] satisfies [string, string, string][] })),
  // What's past the limit still counts on the lines that are there.
  { saves: [["ana", "salt", "2026-12-30T22:00:00Z"], ["ana", "emma", "2026-12-30T21:00:00Z"], ["ana", "dune", "2026-12-30T20:00:00Z"], ["ana", "salt", "2026-12-30T19:00:00Z"]], limit: 2 },
];
const quote = ([user, book, created_at]: (typeof SAVES)[number]["saves"][number], i: number): QuoteSave => ({ id: `${i}`, created_at, user: user ? { id: user } : null, book: book ? { id: book } : null });

const FINISHES: Log[] = [
  ["ana", "salt", 100, "2026-12-30T10:00:00Z"],
  ["ana", "salt", 60, "2026-12-29T10:00:00Z"],
  ["leo", "salt", 100, "2026-12-28T10:00:00Z"],
  ["ana", "emma", 100, "2026-12-27T10:00:00Z"],
];

const NAMES: Record<string, string> = { gavin: "Gavin", ana: "Ana", leo: "Leo" };
interface Given {
  from: string | null;
  emoji: string;
  at: string;
  event?: number;
  achievement?: number;
  copy?: string;
  shelf?: string;
}
const received = ({ from, emoji, at, event, achievement, copy, shelf }: Given): ReceivedCheer => ({
  emoji,
  created_at: at,
  from: from ? { id: from } : null,
  event: event === undefined ? null : { id: event },
  achievement: achievement === undefined ? null : { id: achievement },
  copy: copy === undefined ? null : { id: copy },
  shelf: shelf === undefined ? null : { id: shelf },
});
const CHEERS: Given[][] = [
  [],
  [
    { from: "ana", emoji: "clap", at: "2026-12-30T10:00:00Z", event: 7 },
    { from: "gavin", emoji: "party", at: "2026-12-30T12:00:00Z", event: 7 },
    { from: "gavin", emoji: "clap", at: "2026-12-30T11:00:00Z", event: 7 },
    { from: "leo", emoji: "fire", at: "2026-12-30T11:30:00Z", copy: "c1" },
    { from: "leo", emoji: "clap", at: "2026-12-30T11:20:00Z", achievement: 7 },
    { from: "ana", emoji: "fire", at: "2026-12-30T11:10:00Z", achievement: 7 },
    { from: "ana", emoji: "fire", at: "2026-12-29T11:30:00Z", event: 8 },
    { from: "ana", emoji: "fire", at: "2026-12-29T11:40:00Z", shelf: "c1" },
    { from: "leo", emoji: "party", at: "2026-12-29T11:45:00Z", shelf: "c1" },
    { from: null, emoji: "fire", at: "2026-12-31T11:30:00Z", event: 9 },
    { from: "leo", emoji: "heart", at: "2026-12-31T11:30:00Z", event: 9 },
    { from: "leo", emoji: "fire", at: "2026-12-31T11:30:00Z" },
  ],
];

const card = (over: Partial<Parameters<typeof reviewVerb>[0]>) => ({ status: "finished", rating: null, review: null, finished_on: "2026-12-20", at: "2026-12-20T18:00:00Z", ...over });

export const ACTIVITY_CASES: Record<string, SharedCases> = {
  "activity-days": ask("src/domain/friend-feed.ts", LOGS.map((asked) => ({ zone: "UTC", ...asked })), ({ logs, zone, limit }) => collapseFriendActivity(logs.map(event), zone, limit).map(({ latest, gain }) => ({ index: latest.id, gain }))),
  "activity-gain": ask(
    "src/domain/friend-feed.ts",
    ([[null, 40], [0.9, 40], [1, 40], [10.99, 40], [-3, 40], [30, 100], [30, 99.9]] satisfies [number | null, number][]).map(([gain, percent]) => ({ gain, percent })),
    ({ gain, percent }) => gainLabel(gain, percent),
  ),
  "activity-quotes": ask("src/domain/friend-feed.ts", SAVES.map((asked) => ({ zone: "UTC", ...asked })), ({ saves, zone, limit }) => collapseQuoteSaves(saves.map(quote), zone, limit).map(({ latest, count }) => ({ index: Number(latest.id), count, says: quoteFeedVerb(count) }))),
  "activity-cards": ask(
    "src/domain/friend-feed.ts",
    [[], [["ana", "salt"]], [["ana", "salt"], ["leo", "emma"], ["ana", "emma"]]].map((cards) => ({ logs: FINISHES, cards })),
    ({ logs, cards }) => withoutCardFinishes(logs.map(event), cards.map(([user, book]) => ({ user: { id: user }, book: { id: book } }))).map((e) => e.id),
  ),
  "cheer-tally": ask(
    "src/domain/social.ts",
    [
      { rows: [], me: "ana" },
      { rows: [["clap", "leo"], ["party", "ana"], ["clap", "ana"], ["heart", "leo"]], me: "ana" },
      { rows: [["clap", "leo"]], me: null },
    ],
    ({ rows, me }) => tallyCheers(rows.map(([emoji, from_user]) => ({ emoji, from_user })), me),
  ),
  "cheer-groups": ask("src/domain/social.ts", CHEERS, (cheers) =>
    groupCheers(cheers.map(received)).map(({ key, latest, people, emojis }) => ({ key, at: latest.created_at, people: people.map((p) => p.id), emojis })),
  ),
  "cheer-names": ask("src/domain/social.ts", [["gavin"], ["gavin", "ana"], ["gavin", "ana", "leo"], ["gavin", "ana", "leo", "gavin"], ["gavin", "ana", "leo", "gavin", "ana"]].map((ids) => ids.map((id) => NAMES[id])), cheerNames),
  "cheer-place": ask("src/domain/social.ts", [0, 12.9, 75, 99.99, 100], (percent) => cheerPlace({ event: { percent, book: {} } })),
  "review-verb": ask(
    "src/domain/reviews.ts",
    [
      card({}),
      card({ rating: 8, review: "Oh." }),
      card({ at: "2026-12-28T00:00:00Z" }),
      card({ at: "2026-12-28T00:00:01Z" }),
      card({ at: "2026-12-29T00:00:00Z", rating: 8 }),
      card({ at: "2026-12-29T00:00:00Z", rating: 8, review: "Oh." }),
      card({ at: "2026-12-29T00:00:00Z", review: "" }),
      // The finish was moved to a later day.
      card({ at: "2026-12-11T00:00:00Z", rating: 8 }),
      card({ finished_on: null }),
      card({ finished_on: null, rating: 3 }),
      card({ status: "reading", finished_on: null, rating: 3 }),
      card({ status: "did_not_finish", rating: 3, review: "No." }),
    ],
    reviewVerb,
  ),
  "review-part": ask("src/domain/reviews.ts", [{ review: "Oh.", rating: 3 }, { review: "", rating: 3 }, { review: null, rating: 3 }, { review: null, rating: null }], reviewPart),
  "reply-label": ask("src/domain/reviews.ts", [0, 1, 2, 31], replyLabel),
  "reply-error": ask("src/domain/reviews.ts", ["review_reply_rate_limit", "P0002: review not found", 'violates check constraint "review_replies_body_length"', "timeout", ""], replyError),
  "note-time": ask(
    "src/domain/note-time.ts",
    // The days are this computer's, so none is near a midnight or a New Year.
    ["2026-12-20T12:00:30Z", "2026-12-20T12:00:00Z", "2026-12-20T11:59:30Z", "2026-12-20T11:59:00Z", "2026-12-20T11:00:30Z", "2026-12-20T11:00:00Z", "2026-12-19T12:00:01Z", "2026-12-19T12:00:00Z", "2026-06-05T12:00:00Z", "2025-06-05T12:00:00Z"].map((at) => ({ at, now: "2026-12-20T12:00:00Z" })),
    ({ at, now }) => noteTime(at, new Date(now)),
  ),
};

import { chipCaption, friendStatuses, lastSeenAt, matchFriends, orderFriends, statusLine, statusOf, type FriendStatus } from "./friend-status";
import { SUGGESTION_REASONS, suggestionAction, suggestionLabel, type SuggestionWhy } from "./friend-suggestions";
import { ask, type SharedCases } from "./shared-cases-ask";
import { isReadingNow, type PresenceVia } from "./social";
import { personScore } from "./top-results";

// Friends: what they're up to, who stands first, and why somebody is suggested (shared-cases.ts
// says what these are for).

const NOW = "2026-12-31T12:00:00Z";
const ago = (minutes: number, seconds = 0) => new Date(Date.parse(NOW) - minutes * 60_000 - seconds * 1000).toISOString();
const HOUR = 60;
const DAY = 24 * HOUR;

interface Told {
  reading?: { title: string; startedAt: string; loggedAt?: string };
  latest?: { title: string; percent: number; at: string };
  activeAt?: string;
}

const status = (told: Told): FriendStatus => ({
  reading: told.reading ? { book: { title: told.reading.title }, startedAt: told.reading.startedAt, loggedAt: told.reading.loggedAt ?? null } : null,
  latest: told.latest ? { book: { title: told.latest.title }, percent: told.latest.percent, at: told.latest.at } : null,
  activeAt: told.activeAt ?? null,
});

const SALT = "The Salt Road";
const TOLD: Told[] = [
  {},
  // The reader: minutes round to the nearest.
  ...[0, 0.4, 0.5, 1, 18, 59.6, 60, 65, 150].map((minutes) => ({ reading: { title: SALT, startedAt: ago(minutes) } })),
  // A log: minutes that have passed.
  ...[0, 0.9, 1, 14.9].map((minutes) => ({ reading: { title: SALT, startedAt: ago(40), loggedAt: ago(minutes) } })),
  // A clock that's ahead.
  { reading: { title: SALT, startedAt: ago(-3) } },
  { latest: { title: SALT, percent: 62.9, at: ago(-3) } },
  ...[0, 1, 59, HOUR, 23 * HOUR + 59, DAY, 6 * DAY, 7 * DAY, 30 * DAY, 364 * DAY, 365 * DAY, 800 * DAY].map((minutes) => ({ latest: { title: SALT, percent: 62.9, at: ago(minutes) } })),
  { latest: { title: SALT, percent: 100, at: ago(DAY) } },
  { latest: { title: SALT, percent: 99.99, at: ago(DAY) } },
  { latest: { title: SALT, percent: 0, at: ago(5) } },
  { activeAt: ago(0) },
  { activeAt: ago(3 * HOUR) },
  // The newer of the two says when they were last around.
  { latest: { title: SALT, percent: 10, at: ago(2 * DAY) }, activeAt: ago(5) },
  { latest: { title: SALT, percent: 10, at: ago(5) }, activeAt: ago(2 * DAY) },
  { reading: { title: SALT, startedAt: ago(10) }, latest: { title: "Emma", percent: 10, at: ago(5) }, activeAt: ago(1) },
];

const friend = (id: string, display_name: string, username = id) => ({ id, username, display_name });
const FRIENDS = [
  friend("zoe", "Zoe Park"),
  friend("ana", "ana Reyes"),
  friend("emile", "Émile Roy"),
  friend("ana2", "Ana Reyes", "ana_reads"),
  friend("sam", "Sam O'Dell", "salt_and_ink"),
  friend("ed", "Ed"),
];

interface Crowd {
  reading: { userId: string; title: string; startedAt: string; loggedAt?: string }[];
  activity: { userId: string; title: string; percent: number; at: string }[];
  active: { userId: string; at: string }[];
}
const CROWDS: Crowd[] = [
  { reading: [], activity: [], active: [] },
  {
    reading: [
      { userId: "zoe", title: "Emma", startedAt: ago(30) },
      { userId: "zoe", title: SALT, startedAt: ago(5) },
      { userId: "sam", title: "Dracula", startedAt: ago(20), loggedAt: ago(2) },
      { userId: "stranger", title: "Ulysses", startedAt: ago(1) },
    ],
    activity: [
      { userId: "ed", title: SALT, percent: 40, at: ago(3 * DAY) },
      { userId: "ed", title: "Emma", percent: 12, at: ago(DAY) },
      { userId: "emile", title: "Emma", percent: 80, at: ago(2 * DAY) },
    ],
    active: [
      { userId: "emile", at: ago(HOUR) },
      { userId: "emile", at: ago(DAY) },
      { userId: "ed", at: ago(4 * DAY) },
    ],
  },
  // Two at the same moment stand by name.
  { reading: [], activity: [], active: [{ userId: "zoe", at: ago(9) }, { userId: "ed", at: ago(9) }] },
];

const statusesOf = (crowd: Crowd) =>
  friendStatuses(
    crowd.reading.map(({ title, ...r }) => ({ ...r, book: { title } })),
    crowd.activity.map(({ title, ...a }) => ({ ...a, book: { title } })),
    crowd.active,
  );

const WHYS: SuggestionWhy[] = [
  { reason: "invited_you", club_name: null, mutual_friends: 3 },
  { reason: "joined_from_you", club_name: "Tidewater", mutual_friends: 0 },
  { reason: "club", club_name: "Tidewater", mutual_friends: 2 },
  { reason: "club", club_name: null, mutual_friends: 0 },
  { reason: "club", club_name: "", mutual_friends: 0 },
  ...[0, 1, 2, 12].map((mutual_friends) => ({ reason: "mutual" as const, club_name: null, mutual_friends })),
];

export const FRIENDS_CASES: Record<string, SharedCases> = {
  "friend-line": ask("src/domain/friend-status.ts", TOLD, (told) => statusLine(status(told), new Date(NOW))),
  "friend-chip": ask("src/domain/friend-status.ts", TOLD, (told) => chipCaption(status(told), new Date(NOW))),
  "friend-order": ask("src/domain/friend-status.ts", CROWDS.map((crowd) => ({ friends: FRIENDS, ...crowd })), ({ friends, ...crowd }) => {
    const statuses = statusesOf(crowd);
    return orderFriends(friends, statuses).map(({ id }) => {
      const now = statusOf(statuses, id);
      const seen = lastSeenAt(now);
      return { id, reading: now.reading?.book.title ?? null, latest: now.latest?.book.title ?? null, seen: seen && Date.parse(seen) };
    });
  }),
  "friend-match": ask(
    "src/domain/friend-status.ts",
    ["", "a", " a ", "an", "ANA", "@ana", "@sa", "salt and", "and", "o'd", "reads", "émile", "emile", "park", "zoe p"].map((query) => ({ friends: FRIENDS, query })),
    ({ friends, query }) => matchFriends(friends, query).map((f) => f.id),
  ),
  "friend-now": ask(
    "src/domain/social.ts",
    ([[0, "reader"], [5, "reader"], [5.02, "reader"], [5.02, "log"], [15, "log"], [15.02, "log"], [-1, "reader"], [-1.02, "log"]] satisfies [number, PresenceVia][]).map(([minutes, via]) => ({ updatedAt: ago(minutes), via })),
    ({ updatedAt, via }) => isReadingNow(updatedAt, new Date(NOW), via),
  ),
  "suggestion-label": ask("src/domain/friend-suggestions.ts", WHYS, suggestionLabel),
  "suggestion-action": ask("src/domain/friend-suggestions.ts", SUGGESTION_REASONS, suggestionAction),
  "person-score": ask(
    "src/domain/top-results.ts",
    ["ana", "@ana", " @ana_reads", "ana reads", "ana reyes", "reyes", "salt", "@salt_and_ink", "zz"].flatMap((query) =>
      [FRIENDS[3], FRIENDS[4]].map(({ username, display_name }) => ({ query, username, display_name })),
    ),
    ({ query, ...person }) => personScore(query, person),
  ),
};

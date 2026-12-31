import { type BookPerson, peopleFoldLine, personLine, personNote, sortPeople } from "./book-page";
import { type FinishTime, formatText, paceNote, readingLine } from "./finish-times";
import { ask, type SharedCases } from "./shared-cases-ask";

// Your people on a book's page: in which order they stand, what's said after each name, and how
// quickly the others got through it (shared-cases.ts says what these are for).

type Row = [id: string, status: BookPerson["status"], percent: number, rating: number | null, friend: boolean, updated: string];
const person = ([user_id, status, progress_percent, rating, is_friend, updated_at]: Row): BookPerson => ({
  user_id, username: user_id, display_name: user_id, avatar_url: null, status, progress_percent, format: "ebook", rating, is_friend, updated_at,
});

const ORDERS: Row[][] = [
  [],
  [
    ["quit", "did_not_finish", 30, 2, true, "2026-12-30T10:00:00+00:00"],
    ["wants", "want_to_read", 0, null, true, "2026-12-30T10:00:00+00:00"],
    ["done", "finished", 100, null, true, "2026-12-30T10:00:00+00:00"],
    ["rated", "finished", 100, 7, false, "2026-12-01T10:00:00+00:00"],
    ["behind", "reading", 12.4, null, true, "2026-12-30T10:00:00+00:00"],
    ["ahead", "reading", 80, null, false, "2026-12-01T10:00:00+00:00"],
  ],
  // Friends first, then the latest, then by id.
  [
    ["b", "reading", 50, null, false, "2026-12-30T10:00:00+00:00"],
    ["d", "reading", 50, null, true, "2026-12-01T10:00:00+00:00"],
    ["c", "reading", 50, null, true, "2026-12-02T10:00:00+00:00"],
    ["a", "reading", 50, null, false, "2026-12-30T10:00:00+00:00"],
  ],
];

const STATUSES = ["want_to_read", "reading", "finished", "did_not_finish"] as const;
const FORMATS = ["physical", "ebook", "audiobook"] as const;

const FOLDS: [name: string, status: BookPerson["status"]][][] = [
  [],
  ...STATUSES.map((s): [string, BookPerson["status"]][] => [["Ana Reyes", s]]),
  ...STATUSES.map((s): [string, BookPerson["status"]][] => [["Ana Reyes", s], ["Leo Park", s]]),
  [["Ana Reyes", "reading"], ["Leo Park", "reading"], ["Priya", "reading"]],
  [["Ana Reyes", "reading"], ["Leo Park", "finished"], ["Priya", "reading"], ["Sam", "want_to_read"]],
  [["Ana", "finished"], ["Leo", "finished"], ["Priya", "finished"], ["Sam", "finished"], ["Ines", "finished"]],
];

const time = (user_id: string, display_name: string, days: number | null): FinishTime => ({
  user_id, username: user_id, display_name, avatar_url: null, format: null, place: null, days, day: days == null ? 3 : null, progress_percent: days == null ? 20 : null,
});

export const BOOK_PEOPLE_CASES: Record<string, SharedCases> = {
  "book-people-order": ask("src/domain/book-page.ts", ORDERS, (rows) => sortPeople(rows.map(person)).map((p) => p.user_id)),
  "book-person-line": ask(
    "src/domain/book-page.ts",
    [...STATUSES.map((status) => ({ status, percent: 41.8 })), { status: "reading" as const, percent: 0 }, { status: "reading" as const, percent: 0.99 }, { status: "reading" as const, percent: 1 }],
    ({ status, percent }) => personLine({ status, progress_percent: percent }),
  ),
  "book-person-note": ask("src/domain/book-page.ts", [...FORMATS.map((format) => ({ status: "reading" as const, format })), { status: "finished" as const, format: "ebook" as const }], personNote),
  "book-people-fold": ask("src/domain/book-page.ts", FOLDS, (people) => peopleFoldLine(people.map(([display_name, status]) => ({ display_name, status })))),
  "finish-pace": ask(
    "src/domain/finish-times.ts",
    [
      [],
      [["me", "Sam Rivers", 4]],
      [["ana", "Ana Reyes", null]],
      [["ana", "Ana Reyes", 7]],
      [["me", "Sam Rivers", 2], ["ana", "Ana Reyes", 1]],
      [["leo", "Leo Park", 9], ["ana", "Ana Reyes", 7], ["ines", "Ines", null]],
      // Two as quick: the first of them.
      [["leo", "Leo Park", 1], ["ana", "Ana Reyes", 1]],
    ] as [string, string, number | null][][],
    (rows) => {
      const note = paceNote(rows.map((r) => time(...r)), "me");
      return note && { text: note.text, who: note.who.user_id };
    },
  ),
  "finish-reading": ask("src/domain/finish-times.ts", [{ day: 4, progress_percent: 71.9 }, { day: null, progress_percent: null }], readingLine),
  "finish-format": ask("src/domain/finish-times.ts", [...FORMATS, null], formatText),
};

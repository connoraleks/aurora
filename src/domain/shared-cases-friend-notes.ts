import { friendNoteError, friendsRowValue, sentStatus, spotLabel, waitingLine } from "./friend-notes";
import { ask, type SharedCases } from "./shared-cases-ask";

/** Recommending a book to a friend, and notes that wait at a spot in one. */

const PERCENTS = [-1, 0, 0.4, 1, 44.6, 45, 99, 99.4, 99.9, 100, 101];

const SENT = [
  ...[null, "added" as const].map((outcome) => ({ kind: "recommend" as const, percent: null, reached_at: null, outcome })),
  ...[0, 44.6, 100].flatMap((percent) => [null, "2026-12-15T10:00:00Z"].map((reached_at) => ({ kind: "spot" as const, percent, reached_at, outcome: null }))),
].map((note) => ({ note, name: "Sam" }));

const ROWS = [0, 1, 2, 12].flatMap((waiting) => [0, 1, 2].flatMap((reads) => [0, 1, 2].flatMap((received) => [0, 1, 7].map((sent) => ({ waiting, reads, received, sent })))));

const ERRORS = [
  "friend_note_rate_limit",
  'duplicate key value violates unique constraint "friend_notes_one_recommendation"',
  'new row violates row-level security policy for table "friend_notes"',
  "not_friends",
  "buddy_read_full",
  "not_host",
  "buddy_read_dates",
  "buddy_schedule_invalid",
  "buddy_read_limit",
  "buddy_read_alone",
  "no invitation",
  "not in that buddy read",
  "something else",
  "",
];

const some = (count: number) => new Array<null>(count).fill(null);

export const FRIEND_NOTES_CASES: Record<string, SharedCases> = {
  "note-spots": ask("src/domain/friend-notes.ts", PERCENTS, spotLabel),
  "note-waits": ask("src/domain/friend-notes.ts", PERCENTS, waitingLine),
  "note-sent": ask("src/domain/friend-notes.ts", SENT, ({ note, name }) => sentStatus(note, name)),
  "note-row": ask("src/domain/friend-notes.ts", ROWS, (one) => friendsRowValue({ waiting: some(one.waiting), received: some(one.received), sent: some(one.sent), buddyReads: some(one.reads) })),
  "note-errors": ask("src/domain/friend-notes.ts", ERRORS, friendNoteError),
};

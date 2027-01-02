import { CATEGORY_LABELS, EMAILED_CATEGORIES, NOTIFICATION_KINDS, NOTIFY_CATEGORIES, categoryOf, describeNotification, newForYouRows, notifyPrefs, shortAge, type NotificationData } from "./notifications";
import { ask, type SharedCases } from "./shared-cases-ask";

/** What's new for you: how each one reads, where it leads, and which news goes by email. */

const CLUB = "c1c1c1c1-1111-4111-8111-111111111111";
const SUBJECT = "d2d2d2d2-2222-4222-8222-222222222222";
const BOOK = "b3b3b3b3-3333-4333-8333-333333333333";
const PART = "e4e4e4e4-4444-4444-8444-444444444444";
const [ANA, LEO, MIA] = ["a1", "a2", "a3"];

const inBook = { actor_name: "Ana Reyes", book_title: "The Salt Road", book_id: BOOK };
const inClub = { actor_name: "Ana Reyes", club_name: "Tidewater" };
const meeting = { club_name: "Tidewater", meeting_id: PART, title: "Chapters 1 to 9", starts_at: "2027-01-08T01:30:00+00:00", timezone: "Europe/Lisbon" };
const shelf = { actor_name: "Ana Reyes", actor_ids: [ANA], collection_id: PART, shelf_name: "Slow shit for winter", owner_id: LEO, owner_name: "Leo Park" };
const review = { actor_name: "Ana Reyes", actor_ids: [ANA], book_title: "The Salt Road", user_book_id: PART, reviewer_id: LEO, reviewer_name: "Leo Park" };
const two = { actor_ids: [ANA, LEO] };
const three = { actor_ids: [ANA, LEO, MIA] };

/** What each kind can carry. `{}` is one whose people, club and book are gone. */
const NEWS: Record<string, NotificationData[]> = {
  friend_request: [{}, { actor_name: "Ana Reyes" }],
  friend_accepted: [{ actor_name: "Ana Reyes" }, { actor_name: "Ana Reyes", username: "ana_reads" }],
  message: [{}, { actor_name: "Ana Reyes", snippet: "No shit, chapter 9" }],
  club_message: [inClub],
  message_reply: [{ ...inClub, snippet: "Yes!" }],
  guestbook: [{ actor_name: "Ana Reyes", snippet: "Lovely shelves" }, { actor_name: "Ana Reyes", count: 3, profile_username: "connor_k", snippet: "Again" }, { actor_name: "Ana Reyes", count: 2, ...two, profile_username: "connor_k" }, { actor_name: "Ana Reyes", count: 4, ...three, profile_username: "connor_k" }],
  recommendation: [{ actor_name: "Ana Reyes" }, { ...inBook, snippet: "For the harbor" }],
  recommendation_added: [inBook, { actor_name: "Ana Reyes" }],
  spot_note: [inBook, { ...inBook, percent: 42.01 }, { ...inBook, percent: "42.00" }, { ...inBook, percent: 0 }, { ...inBook, percent: 100 }],
  spot_note_reached: [inBook, { ...inBook, snippet: "That bitch of a storm" }],
  buddy_invite: [inBook],
  buddy_joined: [inBook, { ...inBook, ...two }, { ...inBook, ...three }],
  buddy_week: [{}, { book_title: "The Salt Road", week: 2, weeks: 4, label: "Chapters 5 to 9", ends_on: "2027-01-18" }, { book_title: "The Salt Road", week: 1, label: "", ends_on: "2027-01-03" }, { book_title: "The Salt Road", week: 1, weeks: 2, label: "Part one" }],
  finish_behind: [{}, { book_title: "The Salt Road", book_id: BOOK, finish_by: "2027-01-09", per_day: 14, per_day_unit: "pages" }, { book_title: "The Salt Road", book_id: BOOK, finish_by: "2027-02-28", per_day: 1 }, { book_title: "The Salt Road", finish_by: "2027-01-09", per_day: 1, per_day_unit: "minutes" }, { book_title: "The Salt Road", book_id: BOOK, finish_by: "2027-01-09", per_day: 3, per_day_unit: "percent", started: false }, { book_title: "The Salt Road", per_day: 3, started: true }, { book_title: "The Salt Road", finish_by: "2027-01-09", per_day: 0 }],
  loan_request: [inBook, { actor_name: "Ana Reyes", snippet: "For the damn flight" }],
  loan_lent: [inBook, { ...inBook, due_on: "2027-02-14" }, { actor_name: "Ana Reyes" }],
  loan_asked_back: [inBook, { ...inBook, snippet: "Whenever, no hurry" }],
  loan_due: [inBook, { ...inBook, due_on: "2027-02-14" }],
  loan_past_due: [inBook, { ...inBook, due_on: "2027-02-14" }],
  loan_more_time: [inBook, { ...inBook, due_on: "2027-02-14" }],
  loan_returned: [inBook, { ...inBook, next_name: "Leo Park" }, { ...inBook, next_name: "" }],
  file_request: [inBook, { ...inBook, days: 14 }, { actor_name: "Ana Reyes", days: 1 }],
  file_lent: [{ ...inBook, days: 7 }],
  file_asked_back: [inBook],
  club_invite: [{}, inClub],
  club_owner: [inClub, { club_name: "Tidewater" }, { club_name: "Tidewater", actor_name: "" }],
  reply: [{ ...inBook, snippet: "So true" }, { ...inBook, club_book_id: PART }, { ...inBook, club_book_id: PART, comment_id: SUBJECT, snippet: "What the fuck" }],
  discussion: [{ ...inClub, book_title: "The Salt Road", club_book_id: PART, comment_id: SUBJECT, snippet: "So true" }, { ...inClub, book_title: "The Salt Road", club_book_id: PART, comment_id: SUBJECT, count: 3, actor_ids: [ANA] }, { ...inClub, book_title: "The Salt Road", club_book_id: PART, count: 3, ...two, snippet: "So true" }, { ...inClub, club_book_id: PART, count: 9, ...three }, {}],
  meeting_new: [meeting, { ...meeting, location: "The Anchor" }, { ...meeting, title: undefined, meeting_id: undefined }, { ...meeting, starts_at: undefined, location: "The Anchor" }],
  meeting_changed: [meeting, { club_name: "Tidewater" }],
  meeting_reminder: [{ ...meeting, location: null }],
  meeting_cancelled: [meeting, { club_name: "Tidewater" }],
  round_nominating: [inClub, { ...inClub, nominations_per_member: 1 }, { ...inClub, nominations_per_member: 3, round_title: "February", reopened: true }],
  round_voting: [inClub, { ...inClub, round_title: "February" }],
  nomination_removed: [{ ...inClub, book_title: "The Salt Road", round_status: "nominating", round_title: "February" }, { ...inClub, book_title: "The Salt Road", round_status: "voting", round_title: "February" }, { ...inClub, round_status: "voting" }],
  poll: [inClub, { ...inClub, question: "Which bastard did it?" }],
  club_read: [{ club_name: "Tidewater", book_title: "The Salt Road", club_book_id: PART, status: "current", finish_by: "2027-01-31" }, { club_name: "Tidewater", book_title: "The Salt Road", club_book_id: PART, status: "current" }, { club_name: "Tidewater", book_title: "The Salt Road", status: "upcoming", finish_by: "2027-01-31" }, { club_name: "Tidewater", book_title: "The Salt Road", status: "current", from_vote: true }],
  member_joined: [inClub, { ...inClub, username: "ana_reads", actor_ids: [ANA] }, { ...inClub, username: "ana_reads", ...two }, { ...inClub, ...three }],
  review_reply: [{ ...review, snippet: "Agreed" }, { ...review, part: "rating" }, { ...review, part: "finish", yours: true }, { ...review, ...two, count: 2, snippet: "Agreed" }, { ...review, yours: false }, { ...review, yours: false, actor_ids: [LEO], actor_name: "Leo Park" }, { ...review, yours: false, reviewer_name: undefined, ...three, count: 3 }, { actor_name: "Ana Reyes" }],
  shelf_reply: [{ ...shelf, snippet: "Agreed" }, { ...shelf, ...two, count: 2, snippet: "Agreed" }, { ...shelf, yours: false }, { ...shelf, yours: false, actor_ids: [LEO], actor_name: "Leo Park" }, { ...shelf, yours: false, owner_name: undefined, ...three, count: 3 }, { actor_name: "Ana Reyes" }],
  shelf_suggestion: [{ ...shelf, book_title: "The Goblin Emperor", snippet: "All kindness and court gossip." }, { ...shelf, book_title: "The Goblin Emperor" }, { ...shelf, snippet: "No title" }, { ...shelf, count: 2, book_title: "The Goblin Emperor" }, { ...shelf, count: 2, ...two }, { ...shelf, count: 3, ...three }, {}],
  shelf_suggestion_added: [shelf, { ...shelf, book_title: "The Goblin Emperor" }, { ...shelf, book_title: "The Goblin Emperor", number: 4 }, { ...shelf, book_title: "The Goblin Emperor", number: null }],
  shelf_copied: [shelf, { ...shelf, ...two }, { ...shelf, ...three }, {}],
  friend_review: [{ actor_name: "Ana Reyes", book_title: "The Salt Road", user_book_id: PART }, { actor_name: "Ana Reyes", book_title: "The Salt Road", user_book_id: PART, count: 3 }, { actor_name: "Ana Reyes" }],
  cheer: [
    ...["clap", "fire", "party", "wave", undefined].map((emoji) => ({ actor_name: "Ana Reyes", actor_ids: [ANA], book_title: "The Salt Road", emoji })),
    { actor_name: "Ana Reyes", ...two, emoji: "clap" },
    { ...review, emoji: "fire" }, { ...review, emoji: "fire", part: "rating", ...three }, { ...shelf, emoji: "party" }, { ...shelf, emoji: "party", ...two },
    { actor_name: "Ana Reyes", emoji: "clap", achievement_key: "bookworm" }, { actor_name: "Ana Reyes", emoji: "clap", achievement_key: "not one of ours", ...two }, { actor_name: "Ana Reyes", emoji: "clap", achievement_key: null },
  ],
  duel_challenge: [{ actor_name: "Ana Reyes" }, { actor_name: "Ana Reyes", metric: "pages", length_days: 14 }, { actor_name: "Ana Reyes", metric: "days", length_days: 7 }, { actor_name: "Ana Reyes", metric: "finish", length_days: null, book_title: "The Salt Road" }],
  duel_accepted: [{ actor_name: "Ana Reyes", metric: "finish" }],
  duel_result: [{ actor_name: "Ana Reyes", result: "won" }, { actor_name: "Ana Reyes", result: "lost" }, { actor_name: "Ana Reyes", result: "draw" }, { actor_name: "Ana Reyes" }],
  club_quest: [{ club_name: "Tidewater", quest_kind: "pages", month: "2026-12-01", target: 1900 }, { club_name: "Tidewater", quest_kind: "halfway", book_title: "The Salt Road", target: 50 }, { club_name: "Tidewater", quest_kind: "halfway" }, {}],
  club_goal: [{ ...inClub, goal_event: "set", year: 2027, goal_kind: "books", target: 60 }, { club_name: "Tidewater", goal_event: "reached", year: 2026, goal_kind: "pages", target: 14500 }, { ...inClub, year: 2027, goal_kind: "books", target: 1 }],
  report: [...["user", "review_reply", "shelf_reply", "guestbook", "friend_note", "message", "comment", undefined].map((subject_type) => ({ subject_type })), ...["spam", "harassment", "hate", "sexual", "spoilers", "piracy", "other", "a new one"].map((reason) => ({ subject_type: "comment", reason })), { count: 3, subject_type: "comment", reason: "spam" }],
  feedback: [{ count: 2, snippet: "x" }, { source: "testflight", platform: "ios" }, { platform: "web", snippet: "The covers are slow" }, { platform: "ios" }, { platform: "android" }, { snippet: "" }],
  "something later": [{}, inClub],
};

const named = (kind: string, data: NotificationData, club: string | null, subject: string | null, timeZone = "America/New_York", filterProfanity = true) => ({ kind, club_id: club, subject_id: subject, data, timeZone, filterProfanity });
const ALL = Object.entries(NEWS).flatMap(([kind, all]) => all.flatMap((data) => [named(kind, data, CLUB, SUBJECT), named(kind, data, null, null)]));
const OTHERS = [
  named("meeting_new", meeting, CLUB, PART, "Asia/Tokyo"), named("meeting_cancelled", meeting, CLUB, PART, "Europe/Lisbon"),
  ...["reply", "poll", "shelf_reply", "spot_note_reached"].flatMap((kind) => NEWS[kind].map((data) => named(kind, data, CLUB, SUBJECT, "UTC", false))),
];

const NOW = Date.parse("2026-12-31T12:00:00Z");
const AGO = [-60_000, 0, 59_999, 60_000, 3_599_999, 3_600_000, 86_399_999, 86_400_000, 6 * 86_400_000, 7 * 86_400_000, 30 * 86_400_000, 400 * 86_400_000];

const row = (id: string, kind: string, read: boolean) => ({ id, kind, read_at: read ? "2026-12-31T10:00:00+00:00" : null });
const ROWS = [row("a", "cheer", false), row("b", "reply", false), row("c", "reply", true), row("d", "cheer", true), row("e", "poll", false)];

const STORED = [
  null, {}, "on", [], { replies: null }, { replies: { email: false } }, { replies: { push: false } }, { replies: { email: "no", push: 0 } },
  { discussion: { email: true }, cheers: { push: true, email: true }, messages: { email: true }, later: { email: true } },
];

export const NOTIFICATION_CASES: Record<string, SharedCases> = {
  "notification-words": ask("src/domain/notifications.ts", [...ALL, ...OTHERS], ({ timeZone, filterProfanity, ...one }) => describeNotification(one, { timeZone, filterProfanity })),
  "notification-age": ask("src/domain/notifications.ts", AGO, (ago) => shortAge(new Date(NOW - ago).toISOString(), NOW)),
  "notification-for-you": ask("src/domain/notifications.ts", [true, false].map((skipCheers) => ({ rows: ROWS, skipCheers })), ({ rows, skipCheers }) => newForYouRows(rows, skipCheers).map((one) => one.id)),
  "notification-category": ask("src/domain/notifications.ts", [...NOTIFICATION_KINDS, "something later"], categoryOf),
  "notification-switches": ask("src/domain/notifications.ts", [null], () => NOTIFY_CATEGORIES.map((key) => ({ key, ...CATEGORY_LABELS[key], emailed: EMAILED_CATEGORIES.includes(key) }))),
  "notification-prefs": ask("src/domain/notifications.ts", STORED, notifyPrefs),
};

import {
  chatRows, chatTime, conversationName, conversationPreview, coverHint, coverLine, dayLabel, eventHref, eventLine, linkParts, linkedBook, loadedChat,
  mergeLatest, mergeOlder, sendProblem, sharedBook, stretchLabel, writingNote,
  type ChatEvent, type ChatMessage, type Conversation, type MessagePage, type Writing,
} from "./chat";
import { ask, type SharedCases } from "./shared-cases-ask";

/** Messages: how a chat reads, how its lines stack up, and how its pages join. */

const FROM = "src/domain/chat.ts";
const SITES = ["https://bookworms.live"];
const CLUB = "c1c1c1c1-1111-4111-8111-111111111111";
const BOOK = "b3b3b3b3-3333-4333-8333-333333333333";
const MEETING = "e4e4e4e4-4444-4444-8444-444444444444";
const LINK = `https://bookworms.live/books/${BOOK}`;
const LISBON = "Europe/Lisbon";
const LOS_ANGELES = "America/Los_Angeles";

const ana = { id: "ana", username: "ana_reads", display_name: "Ana Reyes", avatar_url: null };
const leo = { id: "leo", username: "leo_reads", display_name: "Leo Park", avatar_url: null };
const salt = { id: BOOK, title: "The Salt Road", authors: ["Ines Duarte"], cover_url: null };

const said = (id: string, at: string, over: Partial<ChatMessage> = {}): ChatMessage => ({
  id, kind: "text", state: "open", created_at: at, edited_at: null, author: ana, body: `words ${id}`, client_id: null, event: null, hidden: false,
  book: null, percent: null, covered_by_other: false, can_reveal: false, reply: null, reactions: [], ...over,
});
const news = (id: string, at: string, event: ChatEvent | null, over: Partial<ChatMessage> = {}) => said(id, at, { kind: "event", body: null, event, ...over });

const AT = "2026-12-31T18:05:00+00:00";
const withAna: Conversation = { id: "c1", kind: "friends", at: AT, muted: false, unread: 0, writing: "yes", last: null, club: null, friend: ana };
const tide: Conversation = { ...withAna, kind: "club", friend: null, club: { id: CLUB, name: "Tidewater", role: "member", members: 4, book: null } };

const LASTS: (ChatMessage | null)[] = [
  null,
  said("1", AT),
  said("1", AT, { author: leo }),
  said("1", AT, { author: null }),
  said("1", AT, { body: "Oh shit,\n\n  that   storm" }),
  said("1", AT, { author: leo, body: "Oh shit,\n\n  that   storm" }),
  said("1", AT, { body: null }),
  said("1", AT, { state: "covered", body: null, book: salt, percent: 40 }),
  said("1", AT, { state: "covered", body: null, author: leo, book: salt, percent: 40 }),
  said("1", AT, { state: "covered", body: null }),
  said("1", AT, { state: "deleted", body: null }),
  said("1", AT, { state: "hidden", body: null }),
  news("1", AT, { type: "joined" }),
  news("1", AT, { type: "joined" }, { author: leo }),
  news("1", AT, { type: "meeting", title: "Chapters 1 to 9", starts_at: "2027-01-08T01:30:00+00:00" }),
  news("1", AT, null),
];

const EVENTS: ChatEvent[] = [
  { type: "meeting" },
  { type: "meeting", title: "Chapters 1 to 9", meeting_id: MEETING, starts_at: "2027-01-08T01:30:00+00:00" },
  { type: "meeting", title: "", starts_at: "2027-01-08T01:30:00+00:00" },
  { type: "meeting", title: "Chapters 1 to 9", canceled: true },
  { type: "meeting", canceled: true },
  { type: "nominating" }, { type: "nominating", title: "January pick" },
  { type: "voting" }, { type: "voting", title: "January pick" },
  { type: "poll" }, { type: "poll", title: "Snacks?" },
  { type: "book", title: "The Salt Road", book_id: BOOK, status: "current" },
  { type: "book", title: "The Salt Road", book_id: BOOK, status: "finished" },
  { type: "book", title: "The Salt Road", book_id: BOOK, status: "upcoming" },
  { type: "book", title: "The Salt Road" },
  { type: "joined" },
  { type: "something newer", title: "Later" },
];

const TEXTS = [
  "", "Nothing here", `${LINK}`, `Read this ${LINK}`, `${LINK} is so good`, `  ${LINK}\n\nSo good.  `, `I loved ${LINK}, and you?`, `(${LINK})`, `${LINK}.`, `Have you read it? ${LINK}!`,
  `${LINK.toUpperCase()} loud`, `${LINK}/`, `${LINK}?from=chat#friends`, `${LINK}/reviews`, `https://www.example.com/books/${BOOK}`, `https://bookworms.live.evil.example/books/${BOOK}`,
  `https://bookworms.live@evil.example/books/${BOOK}`, `https://evil.example/@bookworms.live/books/${BOOK}`, `https://evil.example\\@bookworms.live/books/${BOOK}`, `https://bookworms.live:8443/books/${BOOK}`, `http://bookworms.live/books/${BOOK}`,
  "https://bookworms.live/books/not-a-book", `First https://example.com/a then ${LINK} then ${LINK.replaceAll("b3", "a3")}`, "See https://example.com/a_(b), ok?", "https:// and http://", "https://?a", "https://.",
  "ftp://example.com and www.example.com", 'He said "https://example.com/x" twice', "<https://example.com/x>", "Https://Example.com/Case", "https://example.com:99999/x", "a https://example.com/?q=1&b=2; b",
];

const DAYS: { at: string; now: string }[] = [
  { at: "2026-12-31T18:05:00+00:00", now: "2026-12-31T18:06:00+00:00" },
  { at: "2026-12-31T18:05:00+00:00", now: "2026-12-31T18:00:00+00:00" },
  { at: "2026-12-31T05:05:00+00:00", now: "2026-12-31T18:00:00+00:00" },
  { at: "2026-12-30T23:59:59.5+00:00", now: "2026-12-31T12:00:00+00:00" },
  { at: "2026-12-25T12:00:00+00:00", now: "2026-12-31T12:00:00+00:00" },
  { at: "2026-12-24T12:00:00+00:00", now: "2026-12-31T12:00:00+00:00" },
  { at: "2026-12-30T12:00:00+00:00", now: "2027-01-02T12:00:00+00:00" },
  { at: "2026-02-03T00:00:00+00:00", now: "2026-12-31T12:00:00+00:00" },
  { at: "2025-12-20T12:00:00+00:00", now: "2026-12-31T12:00:00+00:00" },
];

const NOW = "2026-12-31T20:00:00+00:00";
const TALKS: ChatMessage[][] = [
  [],
  [said("1", "2026-12-31T18:05:00+00:00")],
  // One person within ten minutes, then not, then somebody else, then an hour of quiet.
  [
    said("1", "2026-12-31T12:00:00+00:00"), said("2", "2026-12-31T12:09:59.999+00:00"), said("3", "2026-12-31T12:19:59.999+00:00"), said("4", "2026-12-31T12:20:00+00:00", { author: leo }),
    said("5", "2026-12-31T13:19:59+00:00", { author: leo }), said("6", "2026-12-31T14:19:59+00:00", { author: leo }),
  ],
  // A day that changes in one place and not in another.
  [said("1", "2026-12-30T23:58:00+00:00"), said("2", "2026-12-31T00:02:00+00:00"), said("3", "2026-12-31T07:59:00+00:00"), said("4", "2026-12-31T08:01:00+00:00")],
  [news("1", "2026-12-31T12:00:00+00:00", { type: "joined" }), said("2", "2026-12-31T12:01:00+00:00"), news("3", "2026-12-31T12:02:00+00:00", { type: "joined" }), said("4", "2026-12-31T12:03:00+00:00")],
  // Two who aren't members anymore read as one.
  [said("1", "2026-12-31T12:00:00+00:00", { author: null }), said("2", "2026-12-31T12:01:00+00:00", { author: null }), said("3", "2026-12-31T12:02:00+00:00")],
];

const minute = (n: number) => said(`m${String(n).padStart(2, "0")}`, `2026-12-31T12:${String(n).padStart(2, "0")}:00+00:00`);
const page = (ids: number[], from: number | null): MessagePage => ({ messages: ids.map(minute), next: from === null ? null : { before: minute(from).created_at, before_id: minute(from).id } });
const PAGES: { have: MessagePage; page: MessagePage }[] = [
  { have: page([], null), page: page([2, 1], null) },
  { have: page([3, 2, 1], null), page: page([4, 3, 2], 2) },
  // One was deleted for good in what was asked again.
  { have: page([4, 3, 2, 1], null), page: page([5, 4, 2], 2) },
  { have: page([4, 3, 2], 2), page: page([5, 4, 3], 3) },
  // More came in than a page holds.
  { have: page([3, 2], 2), page: page([9, 8, 7], 7) },
  { have: page([7, 6], 6), page: page([9, 8, 7], 7) },
  { have: page([3, 2], 2), page: page([3, 2, 1], null) },
  { have: page([5, 4], 4), page: page([], null) },
  { have: page([5, 4], 4), page: page([4, 3, 2], 2) },
  { have: page([5, 4], 4), page: page([3, 2, 1], null) },
  // Two in the same moment go by their ids.
  { have: { messages: [said("b", AT), said("a", AT)], next: null }, page: { messages: [said("c", AT), said("b", AT)], next: { before: AT, before_id: "b" } } },
];
const ids = (chat: { messages: ChatMessage[]; next: MessagePage["next"] }) => ({ ids: chat.messages.map((m) => m.id), next: chat.next });

const people = [withAna, tide];
export const CHAT_CASES: Record<string, SharedCases> = {
  "chat-cover": ask(FROM, [-1, 0, 0.01, 41, 41.2, 99.01, 99.99, 100, 120].map((percent) => ({ title: "The Salt Road", percent })), (q) => ({ line: coverLine(q.title, q.percent), hint: coverHint(q.percent) })),
  "chat-names": ask(FROM, [withAna, tide, { ...withAna, friend: null }], conversationName),
  "chat-previews": ask(
    FROM,
    people.flatMap((c) => LASTS.flatMap((last) => [true, false].map((filterProfanity) => ({ conversation: { ...c, last }, me: "leo", filterProfanity, timeZone: filterProfanity ? LISBON : LOS_ANGELES })))),
    (q) => conversationPreview(q.conversation, q.me, q.filterProfanity, q.timeZone),
  ),
  "chat-events": ask(
    FROM,
    EVENTS.flatMap((event) => [ana, null].map((author) => ({ event, author, club: CLUB, timeZone: author ? LISBON : LOS_ANGELES }))),
    (q) => ({ line: eventLine(q.event, "Ana Reyes", q.timeZone), href: eventHref(q.event, q.club, q.author) }),
  ),
  "chat-writing": ask(FROM, ["yes", "not_friends", "off_me", "off_them", "no", "something newer"], (writing) => writingNote(writing as Writing, "Ana Reyes")),
  "chat-problems": ask(FROM, ["54000", "42501", "P0002", null], sendProblem),
  "chat-links": ask(FROM, TEXTS, (text) => ({
    parts: linkParts(text).map((part) => ({ text: part.text, link: part.href !== undefined, book: part.href === undefined ? null : linkedBook(part.href, SITES) })),
    shared: sharedBook(text, SITES),
  })),
  "chat-days": ask(
    FROM,
    DAYS.flatMap((day) => [LISBON, LOS_ANGELES].map((timeZone) => ({ ...day, timeZone }))),
    (q) => ({ day: dayLabel(q.at, q.timeZone, Date.parse(q.now)), time: chatTime(q.at, q.timeZone), stretch: stretchLabel(q.at, false, q.timeZone, Date.parse(q.now)), later: stretchLabel(q.at, true, q.timeZone, Date.parse(q.now)) }),
  ),
  "chat-rows": ask(
    FROM,
    TALKS.flatMap((messages) => [LISBON, LOS_ANGELES].map((timeZone) => ({ messages, timeZone, now: NOW }))),
    (q) => chatRows(q.messages, { timeZone: q.timeZone, now: Date.parse(q.now) }).map((row) => (row.type === "time" ? { key: row.key, label: row.label, first: null } : { key: row.key, label: null, first: row.first })),
  ),
  "chat-pages": ask(FROM, PAGES, (q) => ({ loaded: ids(loadedChat(q.have)), latest: ids(mergeLatest(loadedChat(q.have), q.page)), older: ids(mergeOlder(loadedChat(q.have), q.page)) })),
};

/**
 * Messages: a club's chat and private messages between friends. What the database hands out
 * (20270325000200_chat.sql), and how both apps put it into words and rows. The iPhone app
 * mirrors this in ios/Aurora/Domain/Chat.swift.
 *
 * Who may read what is never decided here: a message comes without its words when it isn't
 * the reader's to read yet, and `state` says why.
 */

import { dayKey, daysBetween } from "./days";
import type { ReactionKind } from "./discussion";
import { formatMeetingTime } from "./meetings";
import { displayText } from "./moderation";
import { reachPercent } from "./progress";

/** The longest message (send_message, messages_body). */
export const MESSAGE_LIMIT = 2000;
export const CHAT_PAGE = 50;
export const CONVERSATION_PAGE = 30;
/** How often an open chat asks for news while the live signal isn't connected. */
export const CHAT_POLL_MS = 30_000;

export interface ChatPerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

export interface ChatBook {
  id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
}

/** A book a message can be about, with how far you are in it. */
export interface ChatPlace extends ChatBook {
  percent: number;
}

/** A line the club's own news adds to its chat. */
export interface ChatEvent {
  type: string;
  title?: string;
  meeting_id?: string;
  starts_at?: string;
  book_id?: string;
  status?: string;
  /** A meeting that is gone: its line has no time and no page of its own. */
  canceled?: boolean;
}

export interface ChatMessage {
  id: string;
  kind: "text" | "event";
  /** Only an 'open' message has words. 'hidden' was taken down by a club admin. */
  state: "open" | "covered" | "deleted" | "hidden";
  created_at: string;
  edited_at: string | null;
  author: ChatPerson | null;
  body: string | null;
  /** The sending app's own id for it, on your messages only. */
  client_id: string | null;
  event: ChatEvent | null;
  /** Taken down for everyone but the club's admins, one of whom is reading it. */
  hidden: boolean;
  book: ChatBook | null;
  percent: number | null;
  /** Someone other than its writer marked it as a spoiler. */
  covered_by_other: boolean;
  /** Covered, about a book the reader doesn't have: they may read it anyway. */
  can_reveal: boolean;
  reply: { id: string; state: ChatMessage["state"]; author_name: string | null; body: string | null } | null;
  reactions: { kind: ReactionKind; count: number; mine: boolean }[];
}

export type Writing = "yes" | "not_friends" | "off_me" | "off_them" | "no";

export interface Conversation {
  id: string;
  kind: "club" | "friends";
  at: string;
  muted: boolean;
  unread: number;
  writing: Writing;
  last: ChatMessage | null;
  club: { id: string; name: string; role: "owner" | "admin" | "member"; members: number; book: (ChatBook & { club_book_id: string }) | null } | null;
  friend: ChatPerson | null;
}

/** One conversation, opened: `books` is what the book button offers. */
export interface OpenConversation extends Conversation {
  books: ChatPlace[];
}

export interface MessagePage {
  /** Newest first. */
  messages: ChatMessage[];
  /** Where the page before it starts, or null at the very beginning. */
  next: { before: string; before_id: string } | null;
}

/** What an open chat holds: oldest first, and where the messages before them start. */
export interface LoadedChat {
  messages: ChatMessage[];
  next: MessagePage["next"];
}

// ---------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------

/** In a covered message's place. */
export function coverLine(title: string, percent: number): string {
  if (percent >= 100) return `About ${title}. Opens when you finish it.`;
  if (percent <= 0) return `About ${title}. Opens when you start it.`;
  return `About ${title}. Opens when you reach ${reachPercent(percent)}%.`;
}

/** Under the book picked for the message being written. */
export function coverHint(percent: number): string {
  if (percent >= 100) return "Covered for anyone who hasn't finished";
  if (percent <= 0) return "Covered for anyone who doesn't have it";
  return `Covered for anyone who hasn't reached ${reachPercent(percent)}%`;
}

export function conversationName(c: Pick<Conversation, "club" | "friend">): string {
  return c.club?.name ?? c.friend?.display_name ?? "Former member";
}

/** The line under a conversation's name in the Messages list. */
export function conversationPreview(c: Conversation, viewerId: string, filterProfanity: boolean, timeZone = "UTC"): string {
  const m = c.last;
  if (!m) return "No messages yet";
  const mine = m.author?.id === viewerId;
  const name = mine ? "You" : (m.author?.display_name ?? "Former member");
  if (m.kind === "event") return m.event ? eventLine(m.event, name, timeZone) : "News from the club";
  if (m.state === "deleted") return "Message deleted";
  if (m.state === "hidden") return "Hidden by a club admin";
  if (m.state === "covered") return c.kind === "club" ? `${name} wrote about ${m.book?.title ?? "a book"}` : `Wrote about ${m.book?.title ?? "a book"}`;
  const words = (mine ? (m.body ?? "") : displayText(m.body ?? "", filterProfanity)).replace(/\s+/g, " ");
  return mine || c.kind === "club" ? `${name}: ${words}` : words;
}

export function eventLine(event: ChatEvent, name: string, timeZone: string): string {
  const title = event.title ?? "";
  switch (event.type) {
    case "meeting":
      if (event.canceled) return `${name} scheduled ${title || "a meeting"}, now canceled`;
      return `${name} scheduled ${title || "a meeting"}${event.starts_at ? `, ${formatMeetingTime(event.starts_at, timeZone)}` : ""}`;
    case "nominating":
      return `Nominations are open for ${title || "the next book"}`;
    case "voting":
      return `Voting is open for ${title || "the next book"}`;
    case "poll":
      return `${name} started a poll: ${title}`;
    case "book":
      if (event.status === "current") return `The club is now reading ${title}`;
      return event.status === "finished" ? `${name} added ${title} to past books` : `${name} added ${title} to the reading list`;
    case "joined":
      return `${name} joined`;
    default:
      // A kind added after this version of the app.
      return "News from the club";
  }
}

export function eventHref(event: ChatEvent, clubId: string, author: Pick<ChatPerson, "username"> | null): string | null {
  switch (event.type) {
    case "meeting":
      return event.meeting_id ? `/clubs/${clubId}/meetings/${event.meeting_id}` : `/clubs/${clubId}/meetings`;
    case "nominating":
    case "voting":
      return `/clubs/${clubId}/vote`;
    case "poll":
      return `/clubs/${clubId}/polls`;
    case "book":
      return event.book_id ? `/books/${event.book_id}` : null;
    case "joined":
      return author ? `/people/${author.username}` : null;
    default:
      return null;
  }
}

/** In the writing box's place when you can't write, or null when you can. */
export function writingNote(writing: Writing, name: string): string | null {
  switch (writing) {
    case "yes":
      return null;
    case "not_friends":
      return `You and ${name} aren't friends on Book Worms, so you can't message each other.`;
    case "off_me":
      return "You turned messages off in Settings.";
    case "off_them":
      return `${name} isn't taking messages right now.`;
    default:
      return "You can't write here anymore.";
  }
}

/** Why a message wasn't sent, from the database's error code. */
export function sendProblem(code?: string | null): string {
  switch (code) {
    case "54000":
      return "That's a lot of messages at once. Wait a moment, then try again.";
    case "42501":
      return "You can't write here right now.";
    case "P0002":
      return "The message you replied to is gone.";
    default:
      return "Not sent. Check your connection and try again.";
  }
}

/** A message's words, with its web addresses picked out to be links. */
export function linkParts(text: string): { text: string; href?: string }[] {
  const parts: { text: string; href?: string }[] = [];
  let at = 0;
  for (const match of text.matchAll(/https?:\/\/[^\s<>"]+/gi)) {
    // The full stop or bracket after an address isn't part of it.
    const href = match[0].replace(/[.,;:!?'")\]]+$/, "");
    if (!URL.canParse(href)) continue;
    if (match.index > at) parts.push({ text: text.slice(at, match.index) });
    parts.push({ text: href, href });
    at = match.index + href.length;
  }
  if (at < text.length) parts.push({ text: text.slice(at) });
  return parts;
}

const BOOK_PAGE = /^\/books\/([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\/?$/i;

/** The book whose page an address opens here (`sites` are ours), or null for any other address. */
export function linkedBook(href: string, sites: readonly string[]): string | null {
  if (!URL.canParse(href)) return null;
  const url = new URL(href);
  if (!sites.some((site) => URL.canParse(site) && new URL(site).host === url.host)) return null;
  return BOOK_PAGE.exec(url.pathname)?.[1].toLowerCase() ?? null;
}

/**
 * The book a message shares, by the first link to one, and the words left beside its card: a
 * link that starts or ends the message goes, one in the middle of a sentence stays.
 */
export function sharedBook(text: string, sites: readonly string[]): { id: string; words: string } | null {
  const parts = linkParts(text);
  for (const [i, part] of parts.entries()) {
    const id = part.href && linkedBook(part.href, sites);
    if (!id) continue;
    const rest = (some: typeof parts) => some.map((p) => p.text).join("").trim();
    const [before, after] = [rest(parts.slice(0, i)), rest(parts.slice(i + 1))];
    return { id, words: before && after ? text : before || after };
  }
  return null;
}

// ---------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------

/** "Today", "Yesterday", "Sunday" within the week, then the date. */
export function dayLabel(iso: string, timeZone: string, now: number = Date.now()): string {
  const at = new Date(iso).getTime();
  const day = dayKey(at, timeZone);
  const today = dayKey(now, timeZone);
  const ago = daysBetween(day, today);
  if (ago <= 0) return "Today";
  if (ago === 1) return "Yesterday";
  const format = (opts: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("en-US", { timeZone, ...opts }).format(at);
  if (ago < 7) return format({ weekday: "long" });
  return day.slice(0, 4) === today.slice(0, 4)
    ? format({ weekday: "short", month: "short", day: "numeric" })
    : format({ month: "short", day: "numeric", year: "numeric" });
}

/** "7:05 PM" */
export function chatTime(iso: string, timeZone: string): string {
  return new Intl.DateTimeFormat("en-US", { hour: "numeric", minute: "2-digit", timeZone }).format(new Date(iso));
}

/** Above a stretch of talk: "Today 9:34 AM", and only "12:45 PM" for a later one the same day. */
export function stretchLabel(iso: string, sameDay: boolean, timeZone: string, now: number = Date.now()): string {
  const time = chatTime(iso, timeZone);
  if (sameDay) return time;
  const day = dayLabel(iso, timeZone, now);
  return /\d$/.test(day) ? `${day}, ${time}` : `${day} ${time}`;
}

/** What one person says within this long of their last message joins it. */
const RUN_MS = 10 * 60_000;
/** A quiet this long ends a stretch of talk: the next message gets a time above it. */
const QUIET_MS = 60 * 60_000;

export type ChatRow =
  | { type: "time"; key: string; label: string }
  /** `first` shows who is talking: the ones after it are the same person's. */
  | { type: "message"; key: string; message: ChatMessage; first: boolean };

/** Messages, oldest first, with the time above each stretch of talk and one person's run joined up. */
export function chatRows(messages: readonly ChatMessage[], { timeZone, now = Date.now() }: { timeZone: string; now?: number }): ChatRow[] {
  const rows: ChatRow[] = [];
  const at = (m: ChatMessage) => new Date(m.created_at).getTime();
  const day = (m: ChatMessage) => dayKey(at(m), timeZone);
  const joins = (a: ChatMessage | undefined, b: ChatMessage) =>
    !!a && a.kind === "text" && b.kind === "text" && a.author?.id === b.author?.id && day(a) === day(b) && at(b) - at(a) < RUN_MS;
  messages.forEach((message, i) => {
    const before = messages[i - 1];
    const sameDay = !!before && day(before) === day(message);
    if (!sameDay || at(message) - at(before) >= QUIET_MS) {
      rows.push({ type: "time", key: `time-${message.id}`, label: stretchLabel(message.created_at, sameDay, timeZone, now) });
    }
    rows.push({ type: "message", key: message.id, message, first: !joins(before, message) });
  });
  return rows;
}

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

const earlier = (a: { created_at: string; id: string }, b: { created_at: string; id: string }) =>
  a.created_at < b.created_at || (a.created_at === b.created_at && a.id < b.id);

export const loadedChat = (page: MessagePage): LoadedChat => ({ messages: [...page.messages].reverse(), next: page.next });

/**
 * The newest page, fetched again. It is the truth from its first message on, so what was
 * edited, deleted or blocked since changes too; older messages already on screen stay. When it
 * doesn't reach back to them, more came in than a page holds: start over from it.
 */
export function mergeLatest(have: LoadedChat, page: MessagePage): LoadedChat {
  const fresh = loadedChat(page);
  if (!page.next) return fresh;
  const from = { created_at: page.next.before, id: page.next.before_id };
  const newest = have.messages.at(-1);
  if (!newest || earlier(newest, from)) return fresh;
  return { messages: [...have.messages.filter((m) => earlier(m, from)), ...fresh.messages], next: have.next };
}

/** The page before the oldest message on screen. */
export function mergeOlder(have: LoadedChat, page: MessagePage): LoadedChat {
  const known = new Set(have.messages.map((m) => m.id));
  return { messages: [...loadedChat(page).messages.filter((m) => !known.has(m.id)), ...have.messages], next: page.next };
}

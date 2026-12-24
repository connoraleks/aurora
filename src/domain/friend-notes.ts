/**
 * Friends and books: recommending a book to a friend, leaving a note that waits at a spot
 * in a book, and buddy reads. The database decides who sees what and when (friend_notes
 * RLS, waiting_notes(), buddy_read()); this holds the limits and the wording. Mirrored on
 * iPhone in ios/Aurora/Domain/FriendNotes.swift.
 */

import { currentWeekIndex, shortDate, type BuddyWeek } from "./buddy-schedule";
import { reachPercent } from "./progress";

export const FRIEND_NOTE_MAX = 280;
/** Readers in one buddy read, the starter included. Bigger groups are what clubs are for. */
export const BUDDY_READ_MAX = 20;

export interface NotePerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

export interface NoteBook {
  id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
}

/** A recommendation, or a note at a spot the viewer may read (their own, or one they've reached). */
export interface FriendNote {
  id: string;
  kind: "recommend" | "spot";
  percent: number | null;
  body: string | null;
  created_at: string;
  reached_at: string | null;
  outcome: "added" | "dismissed" | null;
  author: NotePerson | null;
  recipient: NotePerson | null;
  book: NoteBook | null;
}

/** A note further on: who left it and where, never its words. */
export interface WaitingNote {
  id: string;
  created_at: string;
  percent: number;
  book: NoteBook;
  author: NotePerson;
}

export type BuddyRole = "host" | "cohost" | "reader";

export interface BuddyMember extends NotePerson {
  status: "invited" | "joined";
  role: BuddyRole;
  /** Null unless you and they have both joined. */
  percent: number | null;
  /** They finished and rated it. */
  rated: boolean;
  /** Their rating (1-10), only once you've finished too (or it's yours). */
  rating: number | null;
}

export interface BuddyRead {
  id: string;
  created_at: string;
  ended: boolean;
  /** Date-only, YYYY-MM-DD. */
  starts_on: string | null;
  ends_on: string | null;
  my_status: "invited" | "joined";
  my_role: BuddyRole;
  invited_by: string | null;
  book: NoteBook;
  weeks: BuddyWeek[];
  members: BuddyMember[];
}

const role = (raw: unknown): BuddyRole => (raw === "host" || raw === "cohost" ? raw : "reader");
const dateOnly = (raw: unknown) => (typeof raw === "string" && /^\d{4}-\d{2}-\d{2}/.test(raw) ? raw.slice(0, 10) : null);

/** Hosts and co-hosts set the dates and the schedule, name co-hosts and take people out. */
export const isBuddyHost = (read: Pick<BuddyRead, "my_status" | "my_role" | "ended">) => read.my_status === "joined" && read.my_role !== "reader" && !read.ended;

function person(raw: unknown): NotePerson | null {
  if (!raw || typeof raw !== "object") return null;
  const p = raw as Record<string, unknown>;
  if (typeof p.id !== "string" || typeof p.username !== "string") return null;
  return {
    id: p.id,
    username: p.username,
    display_name: typeof p.display_name === "string" ? p.display_name : p.username,
    avatar_url: typeof p.avatar_url === "string" ? p.avatar_url : null,
  };
}

function book(raw: unknown): NoteBook | null {
  if (!raw || typeof raw !== "object") return null;
  const b = raw as Record<string, unknown>;
  if (typeof b.id !== "string" || typeof b.title !== "string") return null;
  return {
    id: b.id,
    title: b.title,
    authors: Array.isArray(b.authors) ? b.authors.filter((a): a is string => typeof a === "string") : [],
    cover_url: typeof b.cover_url === "string" ? b.cover_url : null,
  };
}

/** What buddy_read() / my_buddy_reads() return, one read; null when it isn't the viewer's to see. */
export function parseBuddyRead(raw: unknown): BuddyRead | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const b = book(r.book);
  if (typeof r.id !== "string" || !b || (r.my_status !== "invited" && r.my_status !== "joined")) return null;
  const members: BuddyMember[] = [];
  for (const m of Array.isArray(r.members) ? r.members : []) {
    const p = person(m);
    const status = (m as Record<string, unknown>)?.status;
    if (!p || (status !== "invited" && status !== "joined")) continue;
    const raw = m as Record<string, unknown>;
    members.push({
      ...p,
      status,
      role: role(raw.role),
      percent: raw.percent == null ? null : Number(raw.percent),
      rated: raw.rated === true,
      rating: raw.rating == null ? null : Number(raw.rating),
    });
  }
  const weeks: BuddyWeek[] = [];
  for (const w of Array.isArray(r.weeks) ? r.weeks : []) {
    const raw = (w ?? {}) as Record<string, unknown>;
    const starts = dateOnly(raw.starts_on);
    const ends = dateOnly(raw.ends_on);
    if (!starts || !ends || typeof raw.label !== "string") continue;
    weeks.push({ label: raw.label, to_percent: Number(raw.to_percent), starts_on: starts, ends_on: ends });
  }
  return {
    id: r.id,
    created_at: String(r.created_at ?? ""),
    ended: r.ended === true,
    starts_on: dateOnly(r.starts_on),
    ends_on: dateOnly(r.ends_on),
    my_status: r.my_status,
    my_role: role(r.my_role),
    invited_by: typeof r.invited_by === "string" ? r.invited_by : null,
    book: b,
    weeks,
    members,
  };
}

export function parseBuddyReads(raw: unknown): BuddyRead[] {
  return (Array.isArray(raw) ? raw : []).map(parseBuddyRead).filter((r): r is BuddyRead => !!r);
}

/** A row of friend_notes with its people and book joined in. */
export function parseFriendNote(raw: unknown): FriendNote | null {
  if (!raw || typeof raw !== "object") return null;
  const n = raw as Record<string, unknown>;
  if (typeof n.id !== "string" || (n.kind !== "recommend" && n.kind !== "spot")) return null;
  return {
    id: n.id,
    kind: n.kind,
    percent: n.percent == null ? null : Number(n.percent),
    body: typeof n.body === "string" && n.body ? n.body : null,
    created_at: String(n.created_at ?? ""),
    reached_at: typeof n.reached_at === "string" ? n.reached_at : null,
    outcome: n.outcome === "added" || n.outcome === "dismissed" ? n.outcome : null,
    author: person(n.author),
    recipient: person(n.recipient),
    book: book(n.book),
  };
}

/** A row of waiting_notes(). */
export function parseWaitingNote(raw: unknown): WaitingNote | null {
  if (!raw || typeof raw !== "object") return null;
  const w = raw as Record<string, unknown>;
  const b = book({ id: w.book_id, title: w.book_title, authors: w.book_authors, cover_url: w.book_cover_url });
  const a = person({ id: w.author_id, username: w.author_username, display_name: w.author_display_name, avatar_url: w.author_avatar_url });
  if (typeof w.id !== "string" || !b || !a) return null;
  return { id: w.id, created_at: String(w.created_at ?? ""), percent: Number(w.percent), book: b, author: a };
}

/** "45%", "Start", "The end". */
export function spotLabel(percent: number): string {
  if (percent <= 0) return "the start";
  if (percent >= 100) return "the end";
  // Where a note waits, so it rounds up like "Opens when you reach" below.
  return `${reachPercent(percent)}%`;
}

/** "Opens when you reach 45%" / "Opens when you finish". */
export function waitingLine(percent: number): string {
  if (percent >= 100) return "Opens when you finish";
  if (percent <= 0) return "Opens when you start";
  return `Opens when you reach ${reachPercent(percent)}%`;
}

/** What the sender sees under a note they left: has the friend got there yet? */
export function sentStatus(note: Pick<FriendNote, "kind" | "reached_at" | "outcome" | "percent">, firstName: string): string {
  if (note.kind === "recommend") return note.outcome === "added" ? `${firstName} has it in their library` : "Sent";
  return note.reached_at ? `${firstName} reached it` : `Waiting for ${firstName} at ${spotLabel(note.percent ?? 0)}`;
}

/** "You're both at 40%", "3 readers", for a buddy read's card. */
export function buddySummary(read: BuddyRead, viewerId: string): string {
  const others = read.members.filter((m) => m.id !== viewerId);
  const names = others.map((m) => m.display_name.split(" ")[0]);
  const list = names.length <= 2 ? names.join(" and ") : `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
  if (read.my_status === "invited") return read.invited_by ? `${read.invited_by} invited you` : "You're invited";
  return list ? `With ${list}` : "Waiting for friends to join";
}

/**
 * One line about the schedule for a buddy read's row: "This week: Chapters 6–10", "Starts
 * Jan 5", "Finish by Feb 1". Null when there's nothing to say. `today` is YYYY-MM-DD.
 */
export function buddyWeekLine(read: Pick<BuddyRead, "weeks" | "starts_on" | "ends_on">, today: string): string | null {
  const i = currentWeekIndex(read.weeks, today);
  if (i != null) return `This week: ${read.weeks[i].label}`;
  if (read.starts_on && today < read.starts_on) return `Starts ${shortDate(read.starts_on)}`;
  if (read.ends_on && today <= read.ends_on) return `Finish by ${shortDate(read.ends_on)}`;
  return null;
}

/** Members in reading order: furthest first, people still invited last. */
export function buddyStandings(read: BuddyRead): BuddyMember[] {
  return [...read.members].sort(
    (a, b) => Number(b.status === "joined") - Number(a.status === "joined") || (b.percent ?? -1) - (a.percent ?? -1) || a.display_name.localeCompare(b.display_name),
  );
}

/** What the database's limits and policies mean, in words. */
export function friendNoteError(message: string): string {
  if (message.includes("friend_note_rate_limit")) return "You've sent a lot today. Try again tomorrow.";
  if (message.includes("friend_notes_one_recommendation")) return "You've already recommended this book to them.";
  if (message.includes("row-level security")) return "You can only send this to a friend.";
  if (message.includes("not_friends")) return "You can only invite friends.";
  if (message.includes("buddy_read_full")) return `A buddy read holds ${BUDDY_READ_MAX} readers. For a bigger group, start a club.`;
  if (message.includes("not_host")) return "Only the hosts can change that.";
  if (message.includes("buddy_read_dates")) return "Pick a finish date after the start, within a year.";
  if (message.includes("buddy_schedule_invalid")) return "That schedule doesn't fit the dates. Split it again.";
  if (message.includes("buddy_read_limit")) return "You can be in ten buddy reads at once. Leave one first.";
  if (message.includes("buddy_read_alone")) return "Pick at least one friend.";
  if (message.includes("no invitation") || message.includes("not in that buddy read")) return "That buddy read isn't open to you anymore.";
  return "That didn't go through. Try again.";
}

/** The short answer on a book's "Friends" row in More. Mirrors FriendNoteCopy.rowValue. */
export function friendsRowValue(n: { received: unknown[]; sent: unknown[]; waiting: unknown[]; buddyReads: unknown[] }): string {
  if (n.waiting.length > 0) return n.waiting.length === 1 ? "1 note waiting" : `${n.waiting.length} notes waiting`;
  if (n.buddyReads.length > 0) return "Buddy read";
  if (n.received.length > 0) return n.received.length === 1 ? "1 from a friend" : `${n.received.length} from friends`;
  if (n.sent.length > 0) return `${n.sent.length} sent`;
  return "Recommend or read together";
}

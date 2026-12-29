/**
 * The club's room: the card at the top of a club's page, made to be proud of (Connor's pick,
 * 2026-12-27). This week's book stands in the light on a shelf, between two books the club has
 * in common and a keepsake at each end; below it are the club's seals and its members' portraits,
 * then what the club has read. The whole page wears the club's color, its emblem's ink.
 *
 * The room's shelf and keepsakes live on clubs (room_shelf, room_keepsakes); what the club has
 * read comes from club_room(), which decides who may see whose books
 * (supabase/migrations/20270405000300_club_room.sql). This module reads both and holds the
 * words and the choices. Pure. Mirrored on iPhone in ios/Aurora/Domain/ClubRoom.swift.
 */

import { INK_COLORS } from "./bookplate";
import { clubInk, type ClubLook } from "./club-look";
import { SUPERLATIVE_TITLES, type ClubSuperlatives } from "./club-superlatives";
import { questTitle, type QuestRow } from "./competition";
import { titleKey } from "./covers";
import { dayKey, daysBetween, formatDay } from "./days";
import { DEFAULT_THEME, parseBook, type PageTheme, type SpaceBook } from "./profile-space";
import { percentText } from "./progress";
import { KEEPSAKES, cleanKeepsakes, type Keepsake, type ShelfStyle } from "./shelf-look";
import { counted, formatCount, listed, possessive } from "./words";

// ---------------------------------------------------------------------------
// How the room is decorated
// ---------------------------------------------------------------------------

/** A room always has a shelf, so there is no "none". */
export const ROOM_SHELVES = ["glass", "oak", "walnut", "white"] as const satisfies readonly ShelfStyle[];
export type RoomShelf = (typeof ROOM_SHELVES)[number];

/** One at each end of the shelf: the first on the left, the second on the right. */
export const MAX_ROOM_KEEPSAKES = 2;
/** In every room from the start. Any other is one the person decorating has earned. */
export const FREE_ROOM_KEEPSAKES: readonly Keepsake[] = ["candle", "plant"];

export interface RoomLook {
  shelf: RoomShelf;
  keepsakes: Keepsake[];
}
export const DEFAULT_ROOM_LOOK: RoomLook = { shelf: "glass", keepsakes: ["candle", "plant"] };

/** A room as it's stored, with anything this app can't draw left out. */
export function parseRoomLook(raw: { room_shelf?: unknown; room_keepsakes?: unknown } | null | undefined): RoomLook {
  if (!raw) return DEFAULT_ROOM_LOOK;
  const shelf = ROOM_SHELVES.find((s) => s === raw.room_shelf) ?? DEFAULT_ROOM_LOOK.shelf;
  return { shelf, keepsakes: Array.isArray(raw.room_keepsakes) ? cleanKeepsakes(raw.room_keepsakes).slice(0, MAX_ROOM_KEEPSAKES) : DEFAULT_ROOM_LOOK.keepsakes };
}

/** As stored on the club. */
export function roomLookToStore(look: RoomLook): { room_shelf: RoomShelf; room_keepsakes: Keepsake[] } {
  const { shelf, keepsakes } = parseRoomLook({ room_shelf: look?.shelf, room_keepsakes: look?.keepsakes });
  return { room_shelf: shelf, room_keepsakes: keepsakes };
}

/** What someone decorating can put out: the two every room has, what's out already, and their own. */
export function roomKeepsakeChoices(earned: readonly Keepsake[], out: readonly Keepsake[]): Keepsake[] {
  return KEEPSAKES.filter((k) => FREE_ROOM_KEEPSAKES.includes(k) || earned.includes(k) || out.includes(k));
}

/** Tapping a keepsake puts it out or away. With both places taken, the one put out first makes room. */
export function toggleRoomKeepsake(out: readonly Keepsake[], keepsake: Keepsake): Keepsake[] {
  if (out.includes(keepsake)) return out.filter((k) => k !== keepsake);
  return [...out, keepsake].slice(-MAX_ROOM_KEEPSAKES);
}

export const ROOM_WORDS = {
  decorate: "Decorate",
  card: "Club card",
  room: "Club room",
  shelf: "Shelf",
  keepsakes: "Keepsakes",
  notEarned: "You can only set out keepsakes you've earned.",
  decorateIntro: "The room is the top of the club's page: the shelf this week's book stands on, with a keepsake at each end. The page takes its color from the club's emblem, in Club look below.",
  keepsakesHint: "Up to two. Every room has the candle and the plant; the rest are ones you've earned for your own shelves.",
  save: "Save room",
  notSaved: "Couldn't save. Only the owner and admins can decorate the club's room.",
} as const;

/** The club's page in its own color. A club with no emblem has no color of its own: the app's look stays. */
export function clubTheme(look: ClubLook): PageTheme | null {
  if (!look.emblem) return null;
  const color = INK_COLORS[clubInk(look)];
  return { ...DEFAULT_THEME, backdrop: "custom", backdropColor: color, accent: "custom", accentColor: color };
}

// ---------------------------------------------------------------------------
// What the club has read
// ---------------------------------------------------------------------------

export interface SharedBook extends SpaceBook {
  /** The members who finished it, by id. */
  readers: string[];
}

export interface MemberReading {
  thisYear: number;
  allTime: number;
}

export interface ClubRoom {
  /** When the club was made. */
  since: string;
  founder: string | null;
  booksRead: number;
  /** Only the members whose reading the viewer may see. */
  members: Map<string, MemberReading>;
  sharedCount: number;
  /** Most readers first. */
  shared: SharedBook[];
}

const whole = (v: unknown): number => (Number.isFinite(Number(v)) ? Math.max(0, Math.floor(Number(v))) : 0);
const list = (v: unknown): unknown[] => (Array.isArray(v) ? v : []);

/** What club_room() returned: null for someone who isn't in the club. */
export function parseClubRoom(raw: unknown): ClubRoom | null {
  if (!raw || typeof raw !== "object") return null;
  const v = raw as Record<string, unknown>;
  if (typeof v.since !== "string") return null;
  const shared = list(v.shared).flatMap((row) => {
    const book = parseBook(row);
    const readers = list((row as { readers?: unknown } | null)?.readers).filter((r): r is string => typeof r === "string");
    return book && readers.length > 1 ? [{ ...book, readers }] : [];
  });
  return {
    since: v.since,
    founder: typeof v.founder === "string" ? v.founder : null,
    booksRead: whole(v.books_read),
    members: new Map(
      list(v.members).flatMap((row) => {
        const m = row as { id?: unknown; this_year?: unknown; all_time?: unknown } | null;
        return typeof m?.id === "string" ? [[m.id, { thisYear: whole(m.this_year), allTime: whole(m.all_time) }] as const] : [];
      }),
    ),
    sharedCount: Math.max(shared.length, whole(v.shared_count)),
    shared,
  };
}

export interface RoomStat {
  value: string;
  label: string;
}

/** "124 books read", "21 in common", "17 days together". A number that is still 0 waits. */
export function roomStats(room: ClubRoom, today: string, timeZone: string): RoomStat[] {
  const days = Math.max(1, daysBetween(dayKey(room.since, timeZone), today));
  return [
    ...(room.booksRead > 0 ? [{ value: formatCount(room.booksRead), label: room.booksRead === 1 ? "book read" : "books read" }] : []),
    ...(room.sharedCount > 0 ? [{ value: formatCount(room.sharedCount), label: "in common" }] : []),
    { value: formatCount(days), label: days === 1 ? "day together" : "days together" },
  ];
}

/**
 * The books on the room's top shelf: this week's in the middle, large, and one on each side of
 * it. Before it stands the one the club finished last (`finished` is latest first), whoever
 * logged it. The rest are books members have in common, then what is up next, then older ones it
 * finished. With no book picked, those fill the shelf by themselves, the last one in the middle.
 */
export function roomShelf<T extends SpaceBook>(
  current: T | null,
  { shared, upNext, finished }: { shared: readonly T[]; upNext: readonly T[]; finished: readonly T[] },
): { before: T | null; current: T | null; after: T | null; middle: T | null } {
  const taken = new Set(current ? [current.id, titleKey(current.title)] : []);
  // Another edition of a book already there is the same book to look at.
  const isTaken = (book: T) => taken.has(book.id) || taken.has(titleKey(book.title));
  const last = finished.find((book) => !isTaken(book));
  const others: T[] = [];
  for (const book of [...(last ? [last] : []), ...shared, ...upNext, ...finished]) {
    if (isTaken(book)) continue;
    taken.add(book.id).add(titleKey(book.title));
    others.push(book);
  }
  if (current) return { before: others[0] ?? null, current, after: others[1] ?? null, middle: null };
  return { before: others[1] ?? null, current: null, after: others[2] ?? null, middle: others[0] ?? null };
}

/** The second shelf holds this many things: seals first, then portraits. */
export const ROOM_PLACES = 6;
export const ROOM_SEALS = 2;

/** Which seals and portraits stand on the second shelf, and how many members are left over ("+3"). */
export function roomPortraits<S, M>(seals: readonly S[], members: readonly M[]): { seals: S[]; members: M[]; more: number } {
  const shown = seals.slice(0, ROOM_SEALS);
  const places = ROOM_PLACES - shown.length;
  // The "+3" stands in a place of its own.
  const people = members.length > places ? members.slice(0, places - 1) : [...members];
  return { seals: shown, members: people, more: members.length - people.length };
}

/** Books in common shown before "All 21": one row. */
export const SHARED_SHOWN = 4;

/** The card before there is anything in it. */
export function sharedEmpty(members: number): string {
  return members < 2 ? "Once someone joins, the books you've both finished show up here." : "Nothing yet. Finish a book someone here has read and it shows up here.";
}

/** Who read it, for a screen reader: "Ana, Sam and Leo". */
export const sharedReaders = (names: readonly string[]): string => (names.length ? listed(names) : "members");

const COUNT_WORDS = ["", "", "both", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];

/** "All four of you have read", before the title of the book the most members have finished. Null when it's only a pair of them. */
export function sharedLine(shared: readonly SharedBook[], members: number): { text: string; book: SharedBook } | null {
  const top = shared[0];
  if (!top) return null;
  const n = top.readers.length;
  const word = COUNT_WORDS[n] ?? formatCount(n);
  if (n >= members) return { text: n === 2 ? "Both of you have read" : `All ${word} of you have read`, book: top };
  if (n < 3) return null;
  return { text: `${word.charAt(0).toUpperCase()}${word.slice(1)} of you have read`, book: top };
}

// ---------------------------------------------------------------------------
// Members
// ---------------------------------------------------------------------------

/**
 * The line under a member's name: where they are in the club's book, else what they have read,
 * else since when they're here (also for someone who keeps their reading to themselves).
 */
export function memberLine({
  current,
  place,
  reading,
  joinedAt,
}: {
  current: { title: string } | null;
  /** Their place in the club's book, when the viewer can see it. */
  place: { percent: number; finished: boolean } | null;
  reading: MemberReading | null;
  joinedAt: string;
}): string {
  if (current && place?.finished) return `Finished ${current.title}`;
  if (current && place && place.percent > 0) return `At ${percentText(place.percent)}`;
  if (reading && reading.thisYear > 0) return `${counted(reading.thisYear, "book")} this year`;
  if (reading && reading.allTime > 0) return `${counted(reading.allTime, "book")} read`;
  return `Joined ${formatDay(joinedAt.slice(0, 10), { month: "long", year: "numeric" })}`;
}

/** One badge a member: a title they hold, else what they are to the club. */
export function memberBadge(member: { user_id: string; role: "owner" | "admin" | "member" }, founder: string | null, superlatives: ClubSuperlatives): string | null {
  const title = superlatives.enabled ? superlatives.titles.find((t) => t.holders.includes(member.user_id)) : undefined;
  if (title) return SUPERLATIVE_TITLES[title.key];
  if (member.user_id === founder) return "Founder";
  return member.role === "owner" ? "Owner" : member.role === "admin" ? "Admin" : null;
}

/** Members listed on the page; the rest are on People. */
export const ROOM_MEMBER_ROWS = 6;

// ---------------------------------------------------------------------------
// Trophies
// ---------------------------------------------------------------------------

/** Seals on the trophies card, earned ones first. */
export const ROOM_TROPHIES = 6;

/** "Next: read 900 pages together in December", from the quest the club is on. */
export function nextTrophy(open: readonly Pick<QuestRow, "kind" | "month" | "target" | "book_title">[]): string | null {
  if (!open[0]) return null;
  const title = questTitle(open[0]);
  return `Next: ${title.charAt(0).toLowerCase()}${title.slice(1)}`;
}

// ---------------------------------------------------------------------------
// The club card: a picture to share
// ---------------------------------------------------------------------------

/** Covers on the picture, most readers first. */
export const CLUB_CARD_COVERS = 5;

export interface ClubCardData {
  clubName: string;
  look: ClubLook;
  stats: RoomStat[];
  books: { title: string; coverUrl: string | null }[];
}

export function clubCard(clubName: string, look: ClubLook, members: number, room: ClubRoom, today: string, timeZone: string): ClubCardData {
  return {
    clubName,
    look,
    stats: [...(members > 0 ? [{ value: formatCount(members), label: members === 1 ? "member" : "members" }] : []), ...roomStats(room, today, timeZone)],
    books: room.shared.slice(0, CLUB_CARD_COVERS).map((b) => ({ title: b.title, coverUrl: b.cover_url })),
  };
}

export const CLUB_CARD = {
  note: "The picture has the club's name, what it has read, and books you have in common. It names nobody.",
  invitePrompt: "Want someone to join?",
  inviteButton: "Invite people",
} as const;

export function clubCardAlt(clubName: string): string {
  return `${possessive(clubName)} club card, on a picture to share`;
}

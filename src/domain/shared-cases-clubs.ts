import { NOT_YET, START_TELLS, startBookQuestion } from "./club-books";
import { bookCardClubLine, clubProgressLabel, clubReading, myProgressLabel, newCommentsLabel, roundLine, type ClubCard } from "./club-cards";
import { booksStatus, chatStatus, CLUB_FINISH_DAYS, clubStanding, finishByShort, finishByStatus, pollsStatus, readingSince, reportsStatus, wishlistStatus } from "./club-hub";
import { declinedNote, inviteErrorMessage, inviteStateLabel, inviteSummary, type ClubInviteState } from "./club-invites";
import { clubColor, clubInk, emblemLabel, parseClubLook } from "./club-look";
import { PAST_WORDS, pastBookIdeas, pastMonths, pastYears, readByLine, readWhen } from "./club-past-books";
import { canChangeRole, canEditClub, canLeave, canRemove, type Role } from "./club-roles";
import { clubTheme, memberLine, parseClubRoom, parseRoomLook, roomShelf, roomStats, type RoomStat } from "./club-room";
import { sharedEmpty, sharedLine, sharedReaders } from "./club-shared-books";
import { titleKey } from "./covers";
import { formatInviteCode, isWellFormedInviteCode, normalizeInviteCode } from "./invites";
import { formatMeetingTime } from "./meetings";
import { passedYou, raceLeft, raceSpots, rankBoard, type RaceRow } from "./race";
import { ask, type SharedCases } from "./shared-cases-ask";
import { projectedPercent } from "./stats";

// Clubs: how one looks, what its cards and its page say, and who is where in its book
// (shared-cases.ts says what these are for).

const EMBLEM = { frame: "round", ink: "navy", motif: "worm", initials: "TR" };
const LOOKS = [
  {},
  { emblem: EMBLEM, motto: "Read slowly", color: "#1F5136" },
  { emblem: EMBLEM },
  { color: "7a1f2b" },
  { color: "green" },
  { motto: "  Read\n\n slowly,   talk\tfast " },
  { motto: "é".repeat(70) },
  { motto: "😀".repeat(61) },
  { motto: `${"a".repeat(59)} b` },
  { motto: 7 },
  // One this app can't draw is none at all.
  { emblem: { frame: "banner", ink: "navy", motif: "worm" } },
  { emblem: { frame: "seal", ink: "forest", motif: "dragon", initials: "ab" } },
  { emblem: { frame: "seal", ink: "forest", motif: "dragon" } },
];

type Percent = number | null;

const place = (user_id: string, progress_percent: number) => ({ user_id, progress_percent });
const NAMES: Record<string, string> = { me: "Me Myself", ana: "Ana", ben: "Ben" };
const STANDINGS = [
  { rows: [], me: "me" },
  { rows: [place("ana", 71.9), place("me", 42.6)], me: "me" },
  { rows: [place("me", 71.9), place("ana", 42.6)], me: "me" },
  // Not a whole percent ahead is a tie, and a tie is a lead.
  { rows: [place("ana", 71.9), place("me", 71.1)], me: "me" },
  { rows: [place("me", 12)], me: "me" },
  { rows: [place("me", 100)], me: "me" },
  { rows: [place("ana", 100), place("me", 100)], me: "me" },
  { rows: [place("ana", 100), place("me", 99.9)], me: "me" },
  { rows: [place("ana", 30), place("ben", 30)], me: "me" },
  { rows: [place("ana", 100), place("ben", 30)], me: "me" },
  { rows: [place("me", 0)], me: "me" },
  { rows: [place("ana", 0), place("me", 0)], me: "me" },
  { rows: [place("ana", 0)], me: null },
];

const NOW = "2027-01-04";
const book = (id: string, readers: unknown) => ({ id, title: id, authors: ["An Author", 3], cover_url: null, readers });
const ROOMS = [
  null,
  "no",
  {},
  { since: "2027-01-04T03:30:00Z", founder: "ana", books_read: 0, members: [], shared_count: 0, shared: [] },
  { since: "2026-12-18T10:00:00Z", founder: null, books_read: 1, members: [{ id: "ana", this_year: 1, all_time: 1 }, { id: 4 }, null], shared_count: 1, shared: [book("one", ["ana", "ben"])] },
  { since: "2023-01-04T10:00:00Z", founder: "ben", books_read: 1240, members: [{ id: "ana", this_year: "2", all_time: 40.7 }, { id: "ben" }], shared_count: 21, shared: [book("one", ["ana", "ben", 5]), book("alone", ["ana"]), { id: "x" }, book("odd", "ana")] },
  { since: "2026-12-18T10:00:00Z", books_read: -4, shared_count: 0, shared: [book("one", ["ana", "ben"])] },
];

const LINES = [
  { current: "Emma", percent: 100, finished: true, thisYear: 3, allTime: 9 },
  { current: "Emma", percent: 41.9, finished: false, thisYear: 3, allTime: 9 },
  { current: "Emma", percent: 0, finished: false, thisYear: 3, allTime: 9 },
  { current: "Emma", percent: null, finished: false, thisYear: 1, allTime: 9 },
  { current: null, percent: 41, finished: false, thisYear: 0, allTime: 1240 },
  { current: null, percent: null, finished: false, thisYear: 0, allTime: 0 },
  { current: "Emma", percent: null, finished: false, thisYear: null, allTime: null },
];

const row = (user_id: string, percent: number, finished = false, week_ago_percent = percent): RaceRow => ({ user_id, percent, week_ago_percent, finished });
const RACES: { rows: RaceRow[]; me: string | null }[] = [
  { rows: [], me: "me" },
  { rows: [row("me", 40)], me: "me" },
  { rows: [row("ana", 71.4), row("me", 42), row("ben", 3)], me: "me" },
  { rows: [row("a", 42.9), row("b", 42.1), row("me", 42.5)], me: "me" },
  { rows: ["a", "b", "c", "d"].map((id) => row(id, 10)), me: "me" },
  { rows: [...["a", "b", "c", "d"].map((id) => row(id, 10)), row("me", 10)], me: "me" },
  { rows: ["a", "b", "c", "d", "e", "f"].map((id) => row(id, 60, true)), me: null },
  { rows: [row("a", 0), row("b", 0), row("me", 0)], me: "me" },
  { rows: [row("a", 100), row("b", 98), row("c", 96), row("me", 95.5)], me: "me" },
  { rows: [row("a", -3), row("b", 120)], me: "me" },
];
const PASSES: { rows: RaceRow[]; me: string | null }[] = [
  { rows: [row("me", 40), row("ana", 50, false, 30), row("ben", 60, false, 39.9), row("cy", 60, false, 40)], me: "me" },
  { rows: [row("me", 40), row("ana", 100, true, 30)], me: "me" },
  { rows: [row("me", 0), row("ana", 50, false, 0)], me: "me" },
  { rows: [row("me", 100), row("ana", 100, false, 0)], me: "me" },
  { rows: [row("me", 40, true), row("ana", 50, false, 0)], me: "me" },
  { rows: [row("ana", 50, false, 0)], me: "me" },
  { rows: [row("ana", 50, false, 0)], me: null },
];

/** What a browser makes of `raceLeft` for a line of 100, with a gap in percent. */
function left(spots: ReturnType<typeof raceSpots>, index: number, gap: number): number {
  const css = raceLeft(spots, index, `${gap}%`);
  const read = /^max\((.+?), min\((.+)\)\)$/.exec(css);
  if (!read) throw new Error(`Not a place: ${css}`);
  const sum = (text: string) => {
    const [, at, , times, by] = /^(?:(-?[\d.]+)%( - ))?(\d+) \* ([\d.]+)%$/.exec(text)!;
    return at === undefined ? Number(times) * Number(by) : Number(at) - Number(times) * Number(by);
  };
  return Math.max(sum(read[1]), Math.min(...read[2].split(", ").map(sum)));
}

const spaceBook = (id: string, title = id) => ({ id, title, authors: [], cover_url: null });
const [HOLLOW, SALT, MAP, GLASS, EMMA] = [["h", "Hollow Pines"], ["s", "Salt and Starlight"], ["m", "A Map of Quiet Rivers"], ["g", "The Glass Orchard"], ["e", "Emma"]].map(([id, title]) => spaceBook(id, title));
const EIGHT = Array.from({ length: 8 }, (_, i) => spaceBook(`${i + 1}`, `Book ${i + 1}`));
const SHELVES = [
  { current: null, finished: [], favorite: null },
  { current: EMMA, finished: [HOLLOW], favorite: null },
  // Another edition of what it reads now, or of one that stands there, is the same book.
  { current: EMMA, finished: [spaceBook("e3", "Émma"), HOLLOW, spaceBook("h2", "HOLLOW  Pines"), SALT], favorite: null },
  { current: null, finished: [HOLLOW, SALT, MAP, GLASS], favorite: null },
  // The favorite keeps a place.
  { current: null, finished: [HOLLOW, SALT, MAP, GLASS], favorite: GLASS.id },
  { current: null, finished: [HOLLOW, SALT, MAP, GLASS], favorite: HOLLOW.id },
  { current: EMMA, finished: [EMMA, HOLLOW], favorite: EMMA.id },
  // Six stand there, and one it loves keeps the last place however long ago that was.
  { current: null, finished: EIGHT, favorite: null },
  { current: null, finished: EIGHT, favorite: "8" },
  { current: null, finished: EIGHT, favorite: "6" },
  { current: EMMA, finished: [spaceBook("e3", "Emma"), ...EIGHT.slice(0, 3), spaceBook("2b", "book 2"), ...EIGHT.slice(3)], favorite: "7" },
];
const TITLES = ["Carl’s Doomsday Scenario", "Carl's  Doomsday Scenario", "Пикник на обочине", "Les Misérables", "7½ Deaths", "7 1/2 Deaths", "7 ½ Deaths", "ﬁn", "!!!", "百年の孤独", "Straße", "İstanbul"];

const readBy = (...sizes: number[]) => sizes.map((n, i) => ({ ...spaceBook(`b${i}`), readers: Array.from({ length: n }, (_, r) => `r${r}`) }));
const SHARED = [
  { books: [], members: 1 },
  { books: [], members: 2 },
  { books: readBy(2), members: 2 },
  { books: readBy(2), members: 3 },
  { books: readBy(3, 2), members: 3 },
  { books: readBy(3), members: 5 },
  { books: readBy(10), members: 12 },
  { books: readBy(11), members: 11 },
  { books: readBy(12), members: 1300 },
  // Somebody left since.
  { books: readBy(4), members: 3 },
];

const ROLES: Role[] = ["owner", "admin", "member"];
const REFUSALS = [
  "They are already in this club", "they were already invited", "Declined recently", "Too many invites today", "Only club admins can invite people", "you can't invite this person", "permission denied", "", undefined,
];

// What a time zone is called elsewhere ("BST", "GMT+1") is the phone's to say.
const ZONES = [
  { zone: "America/New_York", named: true },
  { zone: "America/New_York", named: false },
  { zone: "Europe/London", named: false },
  { zone: "Asia/Kolkata", named: false },
  { zone: "Nowhere/Land", named: false },
];

/** A club's card as far as Home's line goes by it. */
const on = (clubId: string, book: string | null, readers: number, startsAt?: string) =>
  ({ clubId, bookId: book, clubBookId: book && clubId !== "no-place" ? `${clubId}-${book}` : null, readers, meeting: startsAt ? { id: "m", title: "", startsAt, timeZone: "UTC" } : null }) as ClubCard;
const READINGS = [
  [],
  [on("a", null, 3), on("b", "salt", 1)],
  [on("a", "emma", 9), on("b", "salt", 1), on("c", "salt", 4)],
  [on("a", "salt", 9), on("b", "salt", 1, "2027-02-01T10:00:00Z"), on("c", "salt", 1, "2027-02-01T11:30:00+02:00")],
  [on("c", "salt", 2), on("b", "salt", 2), on("a", "salt", 1)],
  [on("no-place", "salt", 9), on("b", "salt", 1)],
];
const LINE = { clubName: "Tidewater", meetingAt: null as string | null, finishBy: null as string | null, today: "2027-01-04" };

export const CLUBS_CASES: Record<string, SharedCases> = {
  "club-start-book": ask("src/domain/club-books.ts", [{ next: "Emma", current: "Salt and Starlight" }, { next: "Emma", current: null }], ({ next, current }) => ({
    question: startBookQuestion(next, current).question,
    detail: startBookQuestion(next, current).detail ?? null,
    tells: START_TELLS,
    notYet: NOT_YET,
    days: CLUB_FINISH_DAYS,
  })),

  "club-reading-since": ask(
    "src/domain/club-hub.ts",
    [
      ...["2027-01-05", "2027-01-04", "2027-01-03", "2026-12-22", "2026-12-21", "2026-11-05", "2026-11-04", "2026-03-20", "2026-01-05", "2026-01-04", "2024-10-26"].map((day) => ({ at: `${day}T12:00:00Z`, zone: "UTC" })),
      // Where you are decides which day it was.
      ...["America/New_York", "Asia/Kolkata", "UTC"].map((zone) => ({ at: "2027-01-03T02:30:00.25+00:00", zone })),
      { at: null, zone: "UTC" },
    ],
    ({ at, zone }) => readingSince(at, NOW, zone),
  ),

  "club-finish-by": ask("src/domain/club-hub.ts", [null, "2027-01-20", "2027-01-05", "2027-01-04", "2027-01-03", "2026-12-01", "2027-12-31", "2028-01-05"], (day) => ({ whole: finishByStatus(day, NOW), short: finishByShort(day, NOW) })),

  "club-books-status": ask(
    "src/domain/club-hub.ts",
    ["Emma", null].flatMap((next) => [0, 1, 19, 20, 21].map((finished) => ({ next, finished }))),
    ({ next, finished }) => booksStatus(next, finished),
  ),

  "club-chat-status": ask("src/domain/club-hub.ts", [null, "You: On my way"], chatStatus),

  "club-polls-status": ask("src/domain/club-hub.ts", [0, 1, 2, 12], (open) => pollsStatus(open)),

  "club-wishlists-status": ask(
    "src/domain/club-hub.ts",
    [0, 1, 12].flatMap((inCommon) => [0, 1, 4].map((lists) => ({ inCommon, lists }))),
    ({ inCommon, lists }) => wishlistStatus(inCommon, lists),
  ),

  "club-reading": ask("src/domain/club-cards.ts", READINGS, (cards) => clubReading("salt", cards)?.clubId ?? null),

  "club-card-line": ask(
    "src/domain/club-cards.ts",
    [
      { ...LINE, zone: "UTC" },
      ...["America/New_York", "UTC"].map((zone) => ({ ...LINE, meetingAt: "2027-01-10T03:00:00Z", finishBy: "2027-01-08", zone })),
      ...["2027-01-08", "2027-01-04", "2027-01-03"].map((finishBy) => ({ ...LINE, finishBy, zone: "UTC" })),
    ],
    ({ zone, ...line }) => bookCardClubLine({ ...line, timeZone: zone }),
  ),

  "club-look": ask("src/domain/club-look.ts", LOOKS, (stored) => {
    const look = parseClubLook(stored);
    const theme = clubTheme(look);
    return { emblem: look.emblem ? { ...look.emblem, initials: look.emblem.initials ?? "" } : null, motto: look.motto, color: look.color, ink: clubInk(look), shown: clubColor(look), theme: theme && { backdrop: theme.backdropColor, accent: theme.accentColor } };
  }),

  "club-emblem": ask(
    "src/domain/club-look.ts",
    [
      { emblem: EMBLEM, club: "Tuesday Readers" },
      { emblem: EMBLEM, club: "The Club" },
      { emblem: { ...EMBLEM, initials: "" }, club: null },
      { emblem: { frame: "seal", ink: "forest", initials: "ABC" }, club: null },
    ],
    ({ emblem, club }) => emblemLabel(parseClubLook({ emblem }).emblem!, club ?? undefined),
  ),

  "club-card-words": ask(
    "src/domain/club-cards.ts",
    [
      { mine: null, average: null, readers: 0, comments: 0, nominations: 0 },
      { mine: 0, average: 0, readers: 2, comments: 1, nominations: 1 },
      { mine: 41.9, average: 50.5, readers: 3, comments: 3, nominations: 3 },
      { mine: 99.9, average: 99.4, readers: 1, comments: -1, nominations: 12 },
      { mine: 100, average: 12, readers: 0, comments: 12, nominations: 0 },
    ] as { mine: Percent; average: Percent; readers: number; comments: number; nominations: number }[],
    ({ mine, average, readers, comments, nominations }) => ({
      mine: myProgressLabel(mine),
      average: clubProgressLabel(average, readers),
      comments: newCommentsLabel(comments),
      voting: roundLine({ id: "r", status: "voting", nominations }),
      nominating: roundLine({ id: "r", status: "nominating", nominations }),
    }),
  ),

  "club-invite-words": ask(
    "src/domain/club-invites.ts",
    [
      { inviter: "Ana Reyes", members: 4, book: "Piranesi", club: "Night Owls" },
      { inviter: null, members: 1, book: null, club: "Night Owls" },
      { inviter: "Ana Reyes", members: 2, book: null, club: "Emma's" },
    ],
    ({ inviter, members, book, club }) => ({ line: inviteSummary({ inviter_name: inviter, member_count: members, current_book_title: book }), declined: declinedNote(club) }),
  ),

  "club-standing": ask("src/domain/club-hub.ts", STANDINGS, ({ rows, me }) => clubStanding(rows, me, (id) => NAMES[id])),

  "club-room": ask(
    "src/domain/club-room.ts",
    [...ROOMS.flatMap((stored) => [0, 1, 3].map((clubBooks) => ({ stored, clubBooks, since: null as RoomStat | null }))), { stored: ROOMS[5], clubBooks: 3, since: { value: "2019", label: "since March" } }],
    ({ stored, clubBooks, since }) => {
      const room = parseClubRoom(stored);
      return (
        room && {
          since: room.since,
          founder: room.founder,
          booksRead: room.booksRead,
          members: Object.fromEntries(room.members),
          sharedCount: room.sharedCount,
          shared: room.shared.map((b) => ({ id: b.id, readers: b.readers })),
          stats: roomStats(room, NOW, "America/New_York", clubBooks, since),
        }
      );
    },
  ),

  "club-member-line": ask("src/domain/club-room.ts", LINES, ({ current, percent, finished, thisYear, allTime }) =>
    memberLine({
      current: current ? { title: current } : null,
      place: percent == null ? null : { percent, finished },
      reading: thisYear == null || allTime == null ? null : { thisYear, allTime },
      joinedAt: "2026-12-05T01:30:00.123+00:00",
    }),
  ),

  "room-look": ask(
    "src/domain/club-room.ts",
    [
      null,
      {},
      { room_shelf: "oak", room_keepsakes: ["cat", "mug"] },
      { room_shelf: "none", room_keepsakes: [] },
      { room_shelf: "marble", room_keepsakes: ["dragon", "cat", "cat", "globe", "mug"] },
      { room_shelf: 3, room_keepsakes: "cat" },
    ],
    (stored) => {
      const look = parseRoomLook(stored);
      return { shelf: look.shelf as string, keepsakes: look.keepsakes as string[] };
    },
  ),

  "title-keys": ask("src/domain/covers.ts", TITLES, titleKey),

  "room-shelf": ask("src/domain/club-room.ts", SHELVES, ({ current, finished, favorite }) => {
    const { last, others } = roomShelf(current, finished, favorite);
    return [last, ...others].flatMap((b) => (b ? [b.id] : []));
  }),

  "shared-books": ask("src/domain/club-shared-books.ts", SHARED, ({ books, members }) => {
    const line = sharedLine(books, members);
    return { empty: sharedEmpty(members), line: line && { text: line.text, book: line.book.id } };
  }),

  "club-read-when": ask(
    "src/domain/club-past-books.ts",
    [{ year: null, month: null }, { year: 2024, month: null }, { year: 2024, month: 3 }, { year: 1999, month: 9 }, { year: 2027, month: 12 }, { year: 2024, month: 13 }, { year: null, month: 5 }],
    (when) => ({ short: readWhen(when), long: readWhen(when, true) }),
  ),

  "club-past-years": ask("src/domain/club-past-books.ts", ["2027-01-02", "2026-12-31"], pastYears),

  "club-past-months": ask(
    "src/domain/club-past-books.ts",
    [{ year: 2027, today: "2027-01-02" }, { year: 2026, today: "2027-01-02" }, { year: 2026, today: "2026-09-30" }, { year: 2026, today: "2026-12-01" }],
    ({ year, today }) => pastMonths(year, today),
  ),

  "club-past-ideas": ask(
    "src/domain/club-past-books.ts",
    [
      { shared: [], has: [] },
      { shared: ["a|Emma", "b|Dune", "c|Circe"], has: [] },
      // The same book by its id, and another edition by its title.
      { shared: ["a|Emma", "b|Dune", "c|Circe"], has: ["a|Emma: a novel", "x|DUNE!"] },
      { shared: Array.from({ length: 24 }, (_, i) => `s${i}|Saga ${i}`), has: ["s0|Saga 0"] },
    ],
    ({ shared, has }) => {
      const book = (said: string) => ({ ...spaceBook(said.split("|")[0]!), title: said.split("|")[1]! });
      return pastBookIdeas(shared.map((s) => ({ ...book(s), readers: [] })), has.map(book)).map((b) => b.id);
    },
  ),

  "club-past-words": ask("src/domain/club-past-books.ts", [0, 1, 2, 3, 50, 1200], (n) => ({ add: PAST_WORDS.add(n), readBy: readByLine(n) })),

  "shared-readers": ask("src/domain/club-shared-books.ts", [[], ["Ana"], ["you", "Ana"], ["you", "Ana", "Leo"]], sharedReaders),

  "club-roles": ask(
    "src/domain/club-roles.ts",
    ROLES.flatMap((me) => ROLES.map((them) => ({ me, them }))),
    ({ me, them }) => ({ leave: canLeave(me), edit: canEditClub(me), remove: canRemove(me, them), role: canChangeRole(me, them) }),
  ),

  "invite-states": ask("src/domain/club-invites.ts", ["can_invite", "member", "invited", "declined", "unavailable"] as ClubInviteState[], inviteStateLabel),

  "invite-refusals": ask("src/domain/club-invites.ts", REFUSALS.map((said) => ({ said: said ?? null })), ({ said }) => inviteErrorMessage(said ?? undefined)),

  "club-reports": ask("src/domain/club-hub.ts", [1, 2, 1200], reportsStatus),

  "race-spots": ask("src/domain/race.ts", RACES, ({ rows, me }) => raceSpots(rows, me)),

  "race-places": ask(
    "src/domain/race.ts",
    RACES.map((race) => ({ ...race, gap: 9 })),
    ({ rows, me, gap }) => {
      const spots = raceSpots(rows, me);
      return spots.map((_, index) => Math.round(left(spots, index, gap) * 1000) / 1000);
    },
  ),

  "race-passed": ask("src/domain/race.ts", PASSES, ({ rows, me }) => passedYou(rows, me)),

  "race-board": ask(
    "src/domain/race.ts",
    [
      [],
      [
        { user_id: "a", days_this_week: 3, books_this_year: 9, streak: 0 },
        { user_id: "b", days_this_week: 7, books_this_year: 0, streak: 2 },
        { user_id: "c", days_this_week: 3, books_this_year: 1, streak: 5 },
        { user_id: "d", days_this_week: 3, books_this_year: 12, streak: 0 },
        { user_id: "e", days_this_week: 3, books_this_year: 9, streak: 0 },
      ],
    ],
    (rows) => rankBoard(rows).map((r) => r.user_id),
  ),

  "invite-codes": ask("src/domain/invites.ts", ["ABCDE-FGHJK", " abcde fghjk ", "ABCDEFGHJ", "ABCDEFGHJKL", "ABCDEFGHI0", "ABCDEFGHJ1", "", "é2345-67899", "23456-789AB"], (typed) => ({
    code: normalizeInviteCode(typed),
    shown: formatInviteCode(typed),
    whole: isWellFormedInviteCode(typed),
  })),

  "meeting-time": ask(
    "src/domain/meetings.ts",
    ["2027-01-05T00:30:00Z", "2027-07-04T16:05:00+00:00", "2027-03-14T07:00:00.5Z", "infinity"].flatMap((at) => ZONES.map((asked) => ({ at, ...asked }))),
    // Which kind of space stands before "PM" is the phone's to pick.
    ({ at, zone, named }) => formatMeetingTime(at, zone, { withZone: named }).replace(/\s/g, " "),
  ),

  "meeting-by-then": ask(
    "src/domain/stats.ts",
    [
      ...[0, 42, 42.5, 99.6, 100].flatMap((percent) => ["2027-01-04", "2027-01-05", "2027-01-11", "2027-03-15"].map((day) => ({ perDay: 1.5 as number | null, percent, day }))),
      // It was yesterday, and nobody knows how fast you read.
      { perDay: 1.5, percent: 42, day: "2027-01-03" },
      { perDay: null, percent: 42, day: "2027-01-11" },
      { perDay: 0.07, percent: 42.4, day: "2027-01-06" },
    ],
    ({ perDay, percent, day }) => projectedPercent({ remaining: "", percentPerDay: perDay, daysLeft: null, finishDate: null }, percent, "2027-01-04", day),
  ),
};

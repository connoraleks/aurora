import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { MIN_CONTRAST, cardFill, contrast, mix, pagePlain, resolveAccent, textMode, textTones } from "./app-theme";
import { BOOKPLATE_INKS, INK_COLORS } from "./bookplate";
import { NO_CLUB_LOOK } from "./club-look";
import {
  CLUB_CARD_COVERS,
  DEFAULT_ROOM_LOOK,
  ROOM_WORDS,
  SHELF_BOOKS,
  clubCard,
  clubTheme,
  memberBadge,
  memberLine,
  nextTrophy,
  parseClubRoom,
  parseRoomLook,
  roomKeepsakeChoices,
  roomLookToStore,
  roomPortraits,
  roomShelf,
  roomStats,
  toggleRoomKeepsake,
} from "./club-room";
import { CLUB_CARD, clubCardAlt } from "./club-card";
import { sharedEmpty, sharedLine, sharedReaders, type SharedBook } from "./club-shared-books";
import { NO_SUPERLATIVES } from "./club-superlatives";

const book = (id: string, title = `Book ${id}`, readers = ["a", "b"]): SharedBook => ({ id, title, authors: [], cover_url: null, readers });
const look = (ink: (typeof BOOKPLATE_INKS)[number]) => ({ emblem: { frame: "round" as const, ink, motif: "book" as const, initials: "" }, motto: "", color: null });

describe("how the room is decorated", () => {
  it("starts on glass with a candle and a plant", () => {
    for (const raw of [null, undefined, {}, { room_shelf: "marble", room_keepsakes: "candle" }]) expect(parseRoomLook(raw)).toEqual(DEFAULT_ROOM_LOOK);
  });

  it("reads what is stored, drops what this app can't draw, and stores it back", () => {
    expect(parseRoomLook({ room_shelf: "oak", room_keepsakes: ["trophy", "spaceship", "trophy", "mug", "plant"] })).toEqual({ shelf: "oak", keepsakes: ["trophy", "mug"] });
    // A shelf with nothing on it is a choice too. "none" isn't: a room has a shelf.
    expect(parseRoomLook({ room_shelf: "none", room_keepsakes: [] })).toEqual({ shelf: "glass", keepsakes: [] });
    expect(roomLookToStore({ shelf: "white", keepsakes: ["candle", "plant", "mug"] })).toEqual({ room_shelf: "white", room_keepsakes: ["candle", "plant"] });
  });

  it("offers the two free keepsakes, your own, and what somebody else put out", () => {
    expect(roomKeepsakeChoices([], [])).toEqual(["plant", "candle"]);
    expect(new Set(roomKeepsakeChoices(["mug"], ["trophy"]))).toEqual(new Set(["plant", "candle", "mug", "trophy"]));
  });

  it("puts keepsakes out and away, two at most", () => {
    expect(toggleRoomKeepsake(["candle", "plant"], "candle")).toEqual(["plant"]);
    expect(toggleRoomKeepsake(["plant"], "mug")).toEqual(["plant", "mug"]);
    expect(toggleRoomKeepsake(["candle", "plant"], "mug")).toEqual(["plant", "mug"]);
  });
});

describe("the club's color", () => {
  it("is its own, else its emblem's, and the app's own look with neither", () => {
    expect(clubTheme(NO_CLUB_LOOK)).toBeNull();
    expect(clubTheme({ ...NO_CLUB_LOOK, motto: "Hi" })).toBeNull();
    // Picked apart from the emblem, with one and without.
    expect(clubTheme({ ...look("forest"), color: "#c1fffe" })!.backdropColor).toBe("#c1fffe");
    expect(clubTheme({ ...NO_CLUB_LOOK, color: "#c1fffe" })!.backdropColor).toBe("#c1fffe");
    const theme = clubTheme(look("forest"))!;
    // The color itself, in Night and in Paper (Connor's pick, 2026-12-24).
    expect(pagePlain(theme, "night").bg).toBe(theme.backdropColor);
    expect(pagePlain(theme, "paper").bg).toBe(theme.backdropColor);
  });

  // Any color at all can be picked: the middling ones are the hardest to read on.
  it.each([...BOOKPLATE_INKS.map((ink) => INK_COLORS[ink]), "#c1fffe", "#808080", "#767676", "#ff0000", "#ffe600", "#ffffff", "#000000"])("can be read in %s, on the page and its cards, Night and Paper", (color) => {
    const theme = clubTheme({ ...NO_CLUB_LOOK, color })!;
    const page = theme.backdropColor!;
    for (const place of ["page", "night", "paper"] as const) {
      const on = place === "page" ? page : cardFill(theme, place)!;
      const t = textTones(theme, place)!;
      for (const share of [1, t.muted, t.faint]) expect(contrast(mix(on, t.ink, share), on), `ink ${share}, ${place}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
      expect(contrast(resolveAccent(theme)![place]!, on), `accent, ${place}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
    }
  });

  it("leaves the app's top bar readable on any page of its own color", () => {
    // White or black, whichever textMode picks: --ink in globals.css, `html:has(.page-themed.page-ink-…) header`.
    const css = readFileSync(join(__dirname, "../app/globals.css"), "utf8");
    expect(css).toMatch(/page-ink-light\) header\[data-scrolled="false"\] \{ --ink: #fff; --ink-muted: #fff; --ink-faint: #fff;/);
    expect(css).toMatch(/page-ink-dark\) header\[data-scrolled="false"\] \{ --ink: #000; --ink-muted: #000; --ink-faint: #000;/);
    // Somebody's own page can be any color, the middling ones being hardest.
    for (const page of [...BOOKPLATE_INKS.map((ink) => clubTheme(look(ink))!.backdropColor!), "#c1fffe", "#808080", "#767676", "#ff0000", "#ffe600"])
      expect(contrast(textMode(page) === "night" ? "#ffffff" : "#000000", page), page).toBeGreaterThanOrEqual(MIN_CONTRAST);
  });
});

const ROOM = {
  since: "2026-12-10T15:00:00Z",
  founder: "a",
  books_read: 87,
  members: [{ id: "a", this_year: 12, all_time: "40" }, { id: null }, { id: "b", this_year: -1 }],
  shared_count: 19,
  shared: [
    { id: "1", title: "Dune", authors: ["Frank Herbert"], cover_url: null, readers: ["a", "b", 7] },
    { id: "2", title: "Alone", authors: [], cover_url: null, readers: ["a"] },
    "nonsense",
  ],
};

describe("what the club has read", () => {
  it("reads club_room(), and nothing for someone who isn't in the club", () => {
    expect(parseClubRoom(null)).toBeNull();
    expect(parseClubRoom({ books_read: 3 })).toBeNull();
    const room = parseClubRoom(ROOM)!;
    expect(room).toMatchObject({ founder: "a", booksRead: 87, sharedCount: 19 });
    expect(room.members).toEqual(new Map([["a", { thisYear: 12, allTime: 40 }], ["b", { thisYear: 0, allTime: 0 }]]));
    // A book only one of them has read isn't in common.
    expect(room.shared.map((b) => [b.title, b.readers])).toEqual([["Dune", ["a", "b"]]]);
  });

  it("counts days in the reader's own time zone and leaves out what is still 0", () => {
    const room = parseClubRoom(ROOM)!;
    expect(roomStats(room, "2026-12-27", "America/New_York")).toEqual([
      { value: "87", label: "books read" },
      { value: "19", label: "in common" },
      { value: "17", label: "days together" },
    ]);
    expect(roomStats({ ...room, booksRead: 1, sharedCount: 0, since: "2026-12-27T15:00:00Z" }, "2026-12-27", "America/New_York")).toEqual([
      { value: "1", label: "book read" },
      { value: "1", label: "day together" },
    ]);
  });

  it("counts the club's own books first", () => {
    const room = parseClubRoom(ROOM)!;
    expect(roomStats(room, "2026-12-27", "America/New_York", 1)[0]).toEqual({ value: "1", label: "club book done" });
    expect(roomStats(room, "2026-12-27", "America/New_York", 12)[0]).toEqual({ value: "12", label: "club books done" });
    expect(roomStats(room, "2026-12-27", "America/New_York", 0)).toHaveLength(3);
  });

  it("stands the book the club finished last first, then the ones before it", () => {
    const [now, last, older, oldest, more] = [book("now"), book("last"), book("older"), book("oldest"), book("more")];
    expect(roomShelf(now, [last])).toEqual({ last, others: [] });
    expect(roomShelf(now, [last, older, oldest, more])).toEqual({ last, others: [older, oldest] });
    expect(roomShelf(null, [])).toEqual({ last: null, others: [] });
  });

  it("leaves out the book on top of the page, in any edition", () => {
    const older = book("older");
    // A book read again: the one finished before it stands there.
    expect(roomShelf(book("now", "Dune"), [book("x", "Dune"), older, book("o2", older.title)])).toEqual({ last: older, others: [] });
  });

  it("keeps a place for the club's favorite, however long ago it was", () => {
    const [a, b, c, d] = [book("a", "A"), book("b", "B"), book("c", "C"), book("d", "D")];
    expect(roomShelf(null, [a, b, c, d], "d")).toEqual({ last: a, others: [b, d] });
    expect(roomShelf(null, [a, b, c, d], "b")).toEqual({ last: a, others: [b, c] });
    expect(roomShelf(null, [a, b, c, d], "gone")).toEqual({ last: a, others: [b, c] });
  });

  it("holds as many as it's asked to, the favorite among them", () => {
    const books = Array.from({ length: 9 }, (_, i) => book(`${i}`));
    const { last, others } = roomShelf(null, books, "8", SHELF_BOOKS);
    expect([last, ...others].map((b) => b?.id)).toEqual(["0", "1", "2", "3", "4", "8"]);
  });

  it("says since when they read together in place of the days, for a club older than its page", () => {
    const stats = roomStats(parseClubRoom(ROOM)!, "2026-12-27", "America/New_York", 3, { value: "2024", label: "since March" });
    expect(stats.at(-1)).toEqual({ value: "2024", label: "since March" });
    expect(stats).toHaveLength(4);
  });

  it("puts two seals at most before the portraits, and says how many are left over", () => {
    expect(roomPortraits([], ["a", "b"])).toEqual({ seals: [], members: ["a", "b"], more: 0 });
    expect(roomPortraits([1, 2, 3], ["a", "b", "c", "d"])).toEqual({ seals: [1, 2], members: ["a", "b", "c", "d"], more: 0 });
    expect(roomPortraits([1, 2, 3], ["a", "b", "c", "d", "e"])).toEqual({ seals: [1, 2], members: ["a", "b", "c"], more: 2 });
    expect(roomPortraits([], Array.from({ length: 9 }, (_, i) => i))).toEqual({ seals: [], members: [0, 1, 2, 3, 4], more: 4 });
  });

  it("says who shares the most read book", () => {
    const four = book("d", "Dune", ["a", "b", "c", "d"]);
    expect(sharedLine([four], 4)).toEqual({ text: "All four of you have read", book: four });
    expect(sharedLine([four], 6)?.text).toBe("Four of you have read");
    expect(sharedLine([book("d")], 2)?.text).toBe("Both of you have read");
    expect(sharedLine([book("d")], 5)).toBeNull();
    expect(sharedLine([], 3)).toBeNull();
    expect(sharedLine([book("d", "Dune", Array.from({ length: 12 }, (_, i) => `${i}`))], 20)?.text).toBe("12 of you have read");
    expect(sharedReaders(["Ana", "Sam", "Leo"])).toBe("Ana, Sam and Leo");
    expect(sharedReaders([])).toBe("members");
    expect(sharedEmpty(1)).not.toBe(sharedEmpty(3));
  });
});

describe("members", () => {
  const joinedAt = "2026-12-10T15:00:00Z";
  it("says where they are, else what they've read, else since when they're here", () => {
    const current = { title: "Dune" };
    const reading = { thisYear: 11, allTime: 40 };
    expect(memberLine({ current, place: { percent: 100, finished: true }, reading, joinedAt })).toBe("Finished Dune");
    // A place in a book rounds down.
    expect(memberLine({ current, place: { percent: 44.9, finished: false }, reading, joinedAt })).toBe("At 44%");
    expect(memberLine({ current, place: { percent: 0, finished: false }, reading, joinedAt })).toBe("11 books this year");
    expect(memberLine({ current: null, place: { percent: 44, finished: false }, reading: { thisYear: 0, allTime: 1 }, joinedAt })).toBe("1 book read");
    expect(memberLine({ current: null, place: null, reading: null, joinedAt })).toBe("Joined December 2026");
  });

  it("gives one badge: a title, else what they are to the club", () => {
    const titles = { ...NO_SUPERLATIVES, enabled: true, titles: [{ key: "talker" as const, amount: 9, holders: ["a"] }] };
    expect(memberBadge({ user_id: "a", role: "owner" }, "a", titles)).toBe("Conversation starter");
    expect(memberBadge({ user_id: "a", role: "owner" }, "a", { ...titles, enabled: false })).toBe("Founder");
    expect(memberBadge({ user_id: "b", role: "owner" }, "a", titles)).toBe("Owner");
    expect(memberBadge({ user_id: "b", role: "admin" }, "a", titles)).toBe("Admin");
    expect(memberBadge({ user_id: "b", role: "member" }, "a", titles)).toBeNull();
  });

  it("names the next trophy", () => {
    expect(nextTrophy([])).toBeNull();
    expect(nextTrophy([{ kind: "pages", month: "2026-12-01", target: 900, book_title: null }])).toBe("Next: read 900 pages together in December");
  });
});

describe("the club card", () => {
  it("counts members first, shows the most read books and names nobody", () => {
    const room = { ...parseClubRoom(ROOM)!, shared: Array.from({ length: 8 }, (_, i) => book(`${i}`)) };
    const card = clubCard("Early Birds", NO_CLUB_LOOK, 4, room, "2026-12-27", "America/New_York");
    expect(card.stats[0]).toEqual({ value: "4", label: "members" });
    expect(card.stats).toHaveLength(4);
    expect(card.books).toHaveLength(CLUB_CARD_COVERS);
    expect(Object.keys(card.books[0]).sort()).toEqual(["coverUrl", "title"]);
    expect(clubCardAlt("Early Birds")).toBe("Early Birds' club card, on a picture to share");
  });
});

describe("the same words on the iPhone", () => {
  const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/ClubRoom.swift"), "utf8");

  it.each([...Object.values(ROOM_WORDS), ...Object.values(CLUB_CARD)])("%s", (words) => {
    expect(swift).toContain(`"${words}"`);
  });
});

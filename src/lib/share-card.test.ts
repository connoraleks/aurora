import { createHash } from "node:crypto";
import sharp from "sharp";
import { afterEach, describe, expect, it, vi } from "vitest";
import { parseTheme } from "@/domain/profile-space";
import { QUOTE_CARD_SHAPES, QUOTE_CARD_SIZES, QUOTE_CARD_THEMES } from "@/domain/quote-card";
import { bookmarkCardData, stackCardData, topShelfCardData, type FinishedCopy } from "@/domain/reading-pictures";
import { SPINE_CLOTHS } from "@/domain/spines";
import type { DayActivity } from "@/domain/stats";
import { yearColorData } from "@/domain/year-color";
import type { ShareCardInput } from "./share-card";

vi.mock("server-only", () => ({}));
const { renderShareCard } = await import("./share-card");

const PNG = [0x89, 0x50, 0x4e, 0x47];

const day = (over: Partial<DayActivity>): DayActivity => ({ date: "2026-12-24", pages: 0, seconds: 0, listenedPages: 0, percent: 0, minutes: 0, ...over });
const copy = (title: string, pages: number, over: Partial<FinishedCopy> = {}): FinishedCopy => ({
  bookId: title,
  title,
  author: "Ursula K. Le Guin",
  genre: null,
  coverUrl: null,
  status: "finished",
  format: "physical",
  finishedOn: "2026-12-01",
  rating: 9,
  pages,
  seconds: null,
  isIssue: false,
  ...over,
});
const genres = ["fantasy", "science-fiction", "horror", "thriller", "dystopian", "classics", "humor"];
const shelf = ["Dune", "The Left Hand of Darkness", "Piranesi", "It", "A Wizard of Earthsea", "Frankenstein; or, The Modern Prometheus", "Hyperion"].map((title, i) => copy(title, [160, 5000, 90, 1200, 320, 40, 480][i], { genre: genres[i] }));

/** The bookmark, the stack and the top shelf, full and nearly empty. */
const readingPictures: ShareCardInput[] = [
  { kind: "bookmark", data: bookmarkCardData(day({ pages: 42, percent: 15 }), [{ title: "Piranesi", coverUrl: null, hidden: false, day: day({ pages: 42, percent: 15 }), to: 76 }])! },
  { kind: "bookmark", data: bookmarkCardData(day({ seconds: 4_800, listenedPages: 40, percent: 0.4 }), [{ title: "Frankenstein; or, The Modern Prometheus, Unabridged", coverUrl: null, hidden: false, day: day({ seconds: 4_800, percent: 0.4 }), to: 0.4 }])! },
  // All of it in a private book: the amount alone.
  { kind: "bookmark", data: bookmarkCardData(day({ pages: 1_240, percent: 80 }), [{ title: "Secret", coverUrl: null, hidden: true, day: day({ pages: 1_240, percent: 80 }), to: 80 }])! },
  { kind: "stack", data: stackCardData(shelf)! },
  { kind: "stack", data: stackCardData([copy("Dune", 612)])! },
  { kind: "top_shelf", data: topShelfCardData(shelf, 1_204)! },
  { kind: "top_shelf", data: topShelfCardData(shelf.slice(0, 3), 3)! },
  { kind: "top_shelf", data: topShelfCardData(shelf.slice(0, 5), 9)! },
];

/** A year of books one after another, and one with a single day in it. */
const yearsInColor: ShareCardInput[] = [
  Array.from({ length: 24 }, (_, i) => {
    const at = `2026-${String(1 + Math.floor(i / 2)).padStart(2, "0")}`;
    return { startedOn: `${at}-${i % 2 ? "17" : "02"}`, finishedOn: `${at}-${i % 2 ? "28" : "15"}` };
  }),
  [{ startedOn: null, finishedOn: "2026-02-14" }],
].map((spans) => ({
  kind: "year_color" as const,
  data: yearColorData({
    year: 2026,
    today: "2026-12-24",
    books: spans.length,
    copies: spans.map((span, i) => ({ title: `The Left Hand of Darkness, Volume ${i}`, palette: SPINE_CLOTHS[i % SPINE_CLOTHS.length], hidden: i === 5, days: new Map(), ...span })),
  })!,
}));

const choice = (title: string, votes: number | null, ahead = false) => ({ title, coverUrl: null, votes, ahead });
/** A vote on what to read next: two to four books, open and over. */
const pickVotes: ShareCardInput[] = [
  { kind: "pick_vote", data: { eyebrow: "Help me pick", title: "What should I read next?", books: [choice("Dune", null), choice("Piranesi", null)], address: "bookworms.live/pick/k7mq2xwp" } },
  { kind: "pick_vote", data: { eyebrow: "The votes are in", title: "My next read, picked by friends", books: [choice("Dune", 4, true), choice("The Left Hand of Darkness", 1), choice("Frankenstein; or, The Modern Prometheus", 0), choice("It", 4, true)], address: "bookworms.live/pick/k7mq2xwp" } },
];

/** A club's card: a full one, and a club made today with no look and nothing read. */
const clubCards: ShareCardInput[] = [
  {
    kind: "club_card",
    data: {
      clubName: "The Night Owls",
      look: { emblem: { frame: "round", ink: "forest", motif: "moon", initials: "NO" }, motto: "One more chapter", color: null },
      stats: [
        { value: "4", label: "members" },
        { value: "124", label: "books read" },
        { value: "21", label: "in common" },
        { value: "17", label: "days together" },
      ],
      books: ["The Tidewater Almanac", "Ember Season", "The Glass Orchard", "Night Ferry", "Frankenstein; or, The Modern Prometheus"].map((title) => ({ title, coverUrl: null })),
    },
  },
  { kind: "club_card", data: { clubName: "The Thursday Evening Slow Readers of Lower Manhattan", look: { emblem: null, motto: "", color: null }, stats: [{ value: "1", label: "member" }, { value: "1", label: "day together" }], books: [] } },
];

/** What a club is voting on: one book to more than there's room for, with an emblem and without. */
const clubShowings: ShareCardInput[] = [1, 2, 4, 5, 8].map((count) => ({
  kind: "club_showing",
  data: {
    clubName: count === 5 ? "The Thursday Evening Slow Readers of Lower Manhattan" : "The Night Owls",
    look: count % 2 ? null : { emblem: { frame: "round", ink: "navy", motif: "moon", initials: "NO" }, motto: "One more chapter", color: null },
    title: count === 1 ? "Read with us next" : "Help us pick our next book",
    books: ["The Tidewater Almanac", "Ember Season", "The Glass Orchard", "Night Ferry", "Frankenstein; or, The Modern Prometheus", "Dune", "It", "Emma"].slice(0, count).map((title) => ({ title, coverUrl: null })),
    more: count === 8 ? "and 3 more" : null,
    address: "Join and vote at bookworms.live",
  },
}));

const TEAL = parseTheme({ backdrop: "custom", backdrop_color: "#005871", accent: "custom", accent_color: "#c1fffe" });

const cards: ShareCardInput[] = [
  ...yearsInColor,
  ...pickVotes,
  ...clubShowings,
  {
    kind: "finished",
    data: { title: "Piranesi", author: "Susanna Clarke", coverUrl: null, format: "physical", startedOn: "2026-12-02", finishedOn: "2026-12-16", rating: 7, pages: 272, seconds: null, bookOfYear: 4, isIssue: false },
  },
  { kind: "streak", data: { current: 23, longest: 41, strip: Array.from({ length: 28 }, (_, i) => i % 3 > 0), pagesInStreak: 1240, atRisk: true } },
  {
    kind: "club_pick",
    data: { clubName: "The Night Owls", status: "current", title: "The Left Hand of Darkness", author: null, coverUrl: null, finishBy: "2027-01-30", members: 6, meeting: null },
  },
  {
    kind: "club_pick",
    data: {
      clubName: "The Night Owls",
      status: "upcoming",
      title: "Piranesi",
      author: "Susanna Clarke",
      coverUrl: null,
      finishBy: null,
      members: 6,
      meeting: null,
      look: { emblem: { frame: "seal", ink: "forest", motif: "moon", initials: "NO" }, motto: "We read slowly, argue kindly and always bring snacks to share", color: null },
    },
  },
  { kind: "checkout_card", named: true, data: { name: "Sam Reader", username: "sam_reader", books: 55, entries: [{ title: "Hyperion", finishedOn: "2026-12-21", rating: 10 }, { title: "Ten Thousand Leagues Under the Très Longue Sea of Łódź", finishedOn: "2025-12-01", rating: 7 }, { title: "Emma", finishedOn: "2025-11-01", rating: null }] } },
  { kind: "checkout_card", named: false, data: { name: "Sam Reader", username: "sam_reader", books: 1, entries: [{ title: "Hyperion", finishedOn: "2026-12-21", rating: 1 }] } },
  { kind: "reading_match", named: true, data: { me: "Bartholomew Finch", friend: "Maya Okafor", percent: 83, books: 12, loved: { title: "We both gave five stars to", books: ["Hyperion", "Piranesi", "Emma", "Dune"].map((title) => ({ title, coverUrl: null })) }, argument: { title: "The Shining", coverUrl: null, mine: 10, theirs: 3 } } },
  { kind: "reading_match", named: false, data: { me: "Sam", friend: "Maya", percent: 100, books: 3, loved: null, argument: null } },
  { kind: "reading_match", named: false, data: { me: "Sam", friend: "Maya", percent: 0, books: 3, loved: null, argument: { title: "The Left Hand of Darkness and Other Very Long Titles of Books", coverUrl: null, mine: 1, theirs: 10 } } },
  { kind: "reading_match", named: false, data: { me: "Sam", friend: "Maya", percent: 96, books: 5, loved: { title: "We both loved", books: [{ title: "Emma", coverUrl: null }] }, argument: null } },
  { kind: "club_finish", data: { clubName: "The Night Owls", title: "Hyperion", author: "Dan Simmons", coverUrl: null, ratings: [10, 10, 9, 8, 4, 9], next: { title: "Dungeon Crawler Carl", status: "upcoming" } } },
  { kind: "club_finish", data: { clubName: "A club with a very long name that goes on", title: "The Left Hand of Darkness and Other Very Long Titles of Books", author: null, coverUrl: null, ratings: [1, 1, ...Array(14).fill(9)], next: null } },
  { kind: "year", data: { year: 2026, books: 23, issues: 2, pages: 7181, seconds: 198_000, covers: [], topRated: { title: "Piranesi", rating: 9 }, busiestMonth: { month: 2, books: 4 } } },
  {
    kind: "month",
    data: {
      month: "2026-11",
      books: 4,
      issues: 0,
      pages: 1240,
      seconds: 22_500,
      days: 21,
      streak: 9,
      bestDay: { date: "2026-11-12", pages: 148 },
      topRated: { title: "Piranesi", rating: 9 },
      covers: [],
    },
    show: ["books", "pages", "streak", "top_rated"],
    covers: true,
  },
  {
    kind: "portrait",
    data: {
      headline: "Night-owl science fiction reader",
      books: 133,
      facts: [
        { label: "Top genres", value: "Science fiction, Fantasy, Mystery" },
        { label: "Format", value: "Paper 55% · Audiobook 30% · Ebook 15%" },
        { label: "When", value: "Mostly late at night, weekends most of all" },
        { label: "Pace", value: "About 9 days a book · 27 books in the last year" },
        { label: "Length", value: "Around 350 pages a book" },
        { label: "Series", value: "Series finisher: 4 read start to finish" },
      ],
    },
  },
  {
    kind: "library_card",
    data: {
      name: "Sam Reader",
      username: "sam_reader",
      since: 2026,
      headline: "Night-owl science fiction reader",
      books: 133,
      // No cover to fetch here, so each favorite is drawn as its title.
      favorites: ["Dune", "The Left Hand of Darkness", "Piranesi", "A Wizard of Earthsea", "Frankenstein; or, The Modern Prometheus"].map((title) => ({ title, coverUrl: null })),
    },
    named: true,
  },
  // A new reader who switched their name off: no portrait yet, nothing finished, no favorites.
  { kind: "library_card", data: { name: "A Reader With A Very Long Name Indeed", username: "long_name", since: 2027, headline: null, books: 0, favorites: [] }, named: false },
  ...clubCards,
  ...readingPictures,
];

describe("renderShareCard", () => {
  // One test for each picture: all of them in one ran out of its minute on a busy machine.
  it.each(cards.map((card, i) => [`${card.kind} (${i + 1})`, card] as const))(
    "draws a PNG of the right size in every shape and look: %s",
    async (_, card) => {
      for (const shape of QUOTE_CARD_SHAPES) {
        for (const theme of QUOTE_CARD_THEMES) {
          const res = await renderShareCard(card, shape, theme);
          const bytes = new Uint8Array(await res.arrayBuffer());
          expect([...bytes.slice(0, 4)], `${shape} ${theme}`).toEqual(PNG);
          const view = new DataView(bytes.buffer);
          // The bookmark is as long as what's on it, whatever shape is asked for.
          if (card.kind === "bookmark") continue;
          expect([view.getUint32(16), view.getUint32(20)]).toEqual([QUOTE_CARD_SIZES[shape].width, QUOTE_CARD_SIZES[shape].height]);
        }
      }
    },
    30_000,
  );

  it("cuts the bookmark out of its background", async () => {
    const [bookmark] = readingPictures;
    const { data, info } = await sharp(Buffer.from(await (await renderShareCard(bookmark, "square", "paper")).arrayBuffer())).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    const alpha = (x: number, y: number) => data[(y * info.width + x) * 4 + 3];
    const [middle, bottom] = [Math.round(info.width / 2), info.height - 60];
    // The corners and the notch are see-through; the strip isn't.
    expect([alpha(2, 2), alpha(2, info.height - 3), alpha(middle, bottom)]).toEqual([0, 0, 0]);
    expect(alpha(70, Math.round(info.height / 2))).toBe(255);
    // A private book leaves only the amount, on a shorter ribbon.
    const alone = await sharp(Buffer.from(await (await renderShareCard(readingPictures[2], "square", "paper")).arrayBuffer())).metadata();
    expect(alone.height!).toBeLessThan(info.height - 300);
  });

  it("never fetches a cover from outside the catalogs", async () => {
    const fetched = vi.spyOn(globalThis, "fetch");
    const res = await renderShareCard(
      { kind: "year", data: { year: 2026, books: 1, issues: 0, pages: 0, seconds: 0, covers: [{ title: "Piranesi", url: "https://example.com/a.jpg" }], topRated: null, busiestMonth: null } },
      "square",
      "night",
    );
    await res.arrayBuffer();
    expect(fetched.mock.calls.filter(([url]) => String(url).includes("example.com"))).toEqual([]);
    fetched.mockRestore();
  });

  it("wears the owner's page color on both sides of the library card, in Night and in Paper", async () => {
    const checkout = cards.find((card) => card.kind === "checkout_card")!;
    const front: ShareCardInput = { kind: "library_card", data: { name: "Sam", username: "sam", since: 2026, headline: null, books: 0, favorites: [] }, named: true };
    const corner = async (card: ShareCardInput, look: "night" | "paper") => {
      const { data } = await sharp(Buffer.from(await (await renderShareCard(card, "square", look)).arrayBuffer())).raw().toBuffer({ resolveWithObject: true });
      return [...data.subarray(0, 3)];
    };
    for (const card of [front, checkout] as (ShareCardInput & { theme?: typeof TEAL })[])
      for (const look of QUOTE_CARD_THEMES) {
        expect(await corner({ ...card, theme: TEAL } as ShareCardInput, look), `${card.kind} ${look}`).toEqual([0x00, 0x58, 0x71]);
        expect(await corner(card, look)).not.toEqual([0x00, 0x58, 0x71]);
      }
  });

  // The gradient paints only inside the text's box, which used to end above a g's tail.
  it("draws the whole of a g in a gradient title", async () => {
    const card = (name: string): ShareCardInput => ({
      kind: "library_card",
      data: { name, username: "reader", since: 2026, headline: null, books: 0, favorites: [] },
      named: true,
    });
    const pixels = async (name: string) => sharp(Buffer.from(await (await renderShareCard(card(name), "square", "paper")).arrayBuffer())).raw().toBuffer({ resolveWithObject: true });
    // The same title but for its last letter: the pictures differ from the x's top to the g's tail.
    const [x, g] = [await pixels("xxxx"), await pixels("xxxg")];
    const rowBytes = x.info.width * x.info.channels;
    const differs = Array.from({ length: x.info.height }, (_, y) => y).filter((y) => x.data.compare(g.data, y * rowBytes, (y + 1) * rowBytes, y * rowBytes, (y + 1) * rowBytes) !== 0);
    // At 96px the g is 78 rows tall; cut off, it was 69.
    expect(differs.at(-1)! - differs[0]).toBeGreaterThan(74);
  });
});

describe("the covers on a year or month picture", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  const book = (id: number, title: string) => ({ title, url: `https://covers.openlibrary.org/b/id/${id}-L.jpg` });
  const year = (covers: { title: string; url: string }[]): ShareCardInput => ({
    kind: "year",
    data: { year: 2026, books: 3, issues: 0, pages: 900, seconds: 0, covers, topRated: null, busiestMonth: null },
  });
  const draw = async (card: ShareCardInput) => Buffer.from(await (await renderShareCard(card, "square", "night")).arrayBuffer());

  /** Every cover loads except the ones with these ids. */
  async function coversExcept(...slow: number[]) {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "");
    const noise = createHash("shake256", { outputLength: 60 * 90 * 3 }).update("cover").digest();
    const art = await sharp(noise, { raw: { width: 60, height: 90, channels: 3 } }).png().toBuffer();
    const real = globalThis.fetch;
    vi.stubGlobal("fetch", async (url: string | URL | Request, init?: RequestInit) => {
      const id = /\/b\/id\/(\d+)-L/.exec(String(url))?.[1];
      if (!id) return real(url, init);
      if (slow.includes(Number(id))) throw new Error("timed out");
      return new Response(new Uint8Array(art), { headers: { "content-type": "image/png" } });
    });
  }

  it("keeps the place of a cover that wouldn't load", async () => {
    await coversExcept(2);
    const withGap = await draw(year([book(1, "Dune"), book(2, "Piranesi"), book(3, "Frankenstein")]));
    const without = await draw(year([book(1, "Dune"), book(3, "Frankenstein")]));
    const renamed = await draw(year([book(1, "Dune"), book(2, "Babel"), book(3, "Frankenstein")]));
    expect(withGap.equals(without)).toBe(false);
    // The tile carries the book's title.
    expect(withGap.equals(renamed)).toBe(false);
  });

  it("fills in from the next books first, and draws no row when nothing loads", async () => {
    await coversExcept(2);
    const many = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16].map((id) => book(id, `Book ${id}`));
    expect((await draw(year(many))).equals(await draw(year([])))).toBe(false);
    expect((await draw(year(many))).equals(await draw(year(many.filter((b) => !b.url.includes("/2-L")))))).toBe(true);
    expect((await draw(year([book(2, "Piranesi")]))).equals(await draw(year([])))).toBe(true);
  });
});

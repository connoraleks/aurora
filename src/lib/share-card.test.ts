import { createHash } from "node:crypto";
import sharp from "sharp";
import { afterEach, describe, expect, it, vi } from "vitest";
import { QUOTE_CARD_SHAPES, QUOTE_CARD_SIZES, QUOTE_CARD_THEMES } from "@/domain/quote-card";
import type { ShareCardInput } from "./share-card";

vi.mock("server-only", () => ({}));
const { renderShareCard } = await import("./share-card");

const PNG = [0x89, 0x50, 0x4e, 0x47];

const cards: ShareCardInput[] = [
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
      look: { emblem: { frame: "seal", ink: "forest", motif: "moon", initials: "NO" }, motto: "We read slowly, argue kindly and always bring snacks to share" },
    },
  },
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
];

describe("renderShareCard", () => {
  it("draws a PNG of the right size for every picture, shape and look", async () => {
    for (const card of cards) {
      for (const shape of QUOTE_CARD_SHAPES) {
        for (const theme of QUOTE_CARD_THEMES) {
          const res = await renderShareCard(card, shape, theme);
          const bytes = new Uint8Array(await res.arrayBuffer());
          expect([...bytes.slice(0, 4)], `${card.kind} ${shape} ${theme}`).toEqual(PNG);
          const view = new DataView(bytes.buffer);
          expect([view.getUint32(16), view.getUint32(20)]).toEqual([QUOTE_CARD_SIZES[shape].width, QUOTE_CARD_SIZES[shape].height]);
        }
      }
    }
  }, 60_000);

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

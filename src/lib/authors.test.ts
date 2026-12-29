import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const openLibrary = vi.fn<(url: string) => Promise<unknown>>();
vi.mock("@/lib/open-library", () => ({ openLibraryJson: (url: string) => openLibrary(url) }));
vi.mock("@/lib/book-search", () => ({ knownBooks: async () => new Map() }));
vi.mock("@/lib/book-series", () => ({ seriesOfTitles: async () => ({}) }));
vi.mock("@/lib/suggested-covers", () => ({ wearLibraryCovers: async () => {} }));

import { worksByAuthor } from "./authors";

/** An author with this many books: "Book 0" is the most read. */
const catalog = (many: number) => Array.from({ length: many }, (_, i) => ({ key: `/works/OL${i + 1}W`, title: `Book ${i}`, author_name: ["Ann Vale"], cover_i: i + 1, language: ["eng"] }));
const answer = (url: string, books = catalog(130)) => {
  const { limit, offset } = Object.fromEntries(new URL(url).searchParams);
  return { docs: books.slice(Number(offset), Number(offset) + Number(limit)) };
};
const offsetOf = (url: string) => Number(new URL(url).searchParams.get("offset"));

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  openLibrary.mockReset().mockImplementation(async (url) => answer(url));
});

describe("an author's books", () => {
  it("asks for them in small parts at once, and joins the parts in order", async () => {
    let live = 0;
    let peak = 0;
    openLibrary.mockImplementation(async (url) => {
      peak = Math.max(peak, ++live);
      // The first part is the last to arrive.
      await new Promise((done) => setTimeout(done, 20 - offsetOf(url) / 5));
      live -= 1;
      return answer(url);
    });
    const books = await worksByAuthor("Ann Vale", "OL1A", { limit: 80 });
    expect(books.map((b) => b.title)).toEqual(Array.from({ length: 80 }, (_, i) => `Book ${i}`));
    expect(openLibrary.mock.calls.map(([url]) => offsetOf(url))).toEqual([0, 25, 50, 75]);
    expect(peak).toBe(4);
  });

  it("shows the parts that arrived, but fails without the first", async () => {
    const without = (gone: number) => async (url: string) => {
      if (offsetOf(url) === gone) throw new Error("too slow");
      return answer(url);
    };
    openLibrary.mockImplementation(without(50));
    expect(await worksByAuthor("Ann Vale", "OL1A", { limit: 80 })).toHaveLength(75);
    openLibrary.mockImplementation(without(0));
    await expect(worksByAuthor("Ann Vale", "OL1A")).rejects.toThrow("too slow");
  });

  it("lists a book once when it moved from one part to the next between questions", async () => {
    openLibrary.mockImplementation(async (url) => (offsetOf(url) === 25 ? { docs: catalog(50).slice(24, 49) } : answer(url, catalog(50))));
    const titles = (await worksByAuthor("Ann Vale", "OL1A", { limit: 80 })).map((b) => b.title);
    expect(new Set(titles).size).toBe(titles.length);
    expect(titles).toHaveLength(49);
  });
});

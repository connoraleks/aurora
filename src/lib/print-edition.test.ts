import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const ask = vi.fn<(url: string, options?: { timeoutMs?: number }) => Promise<unknown>>();
vi.mock("@/lib/open-library", () => ({ openLibraryJson: (url: string, options: { timeoutMs?: number }) => ask(url, options) }));

import { findPrintIsbn } from "./print-edition";

const asked = () => ask.mock.calls.map(([url]) => url);

const EBOOK = "9780593135211";
const SOFT = "9780593135228";
const BY_ISBN = `https://openlibrary.org/api/books?bibkeys=ISBN:${EBOOK}&format=json&jscmd=details`;
const EDITIONS = "https://openlibrary.org/works/OL21745884W/editions.json?limit=200";
const answers: Record<string, unknown> = {
  [BY_ISBN]: { [`ISBN:${EBOOK}`]: { details: { works: [{ key: "/works/OL21745884W" }] } } },
  [EDITIONS]: { entries: [{ title: "Project Hail Mary", isbn_13: [SOFT], physical_format: "Paperback", publish_date: String(new Date().getFullYear() - 1) }] },
};
const book = { title: "Project Hail Mary", isbn13: EBOOK, open_library_id: null as string | null };

beforeEach(() => {
  ask.mockReset();
  ask.mockImplementation(async (url) => answers[url] ?? {});
});
afterEach(() => vi.unstubAllEnvs());

const page = (offset: number) => `${EDITIONS}&offset=${offset}`;
const classic = { ...book, title: "Emma", isbn13: null, open_library_id: "OL21745884W" };
const emma = { title: "Emma", isbn_13: [SOFT], physical_format: "Paperback", publish_date: String(new Date().getFullYear() - 1) };

describe("findPrintIsbn", () => {
  it("looks through a classic's first thousand editions, and no more", async () => {
    ask.mockImplementation(async (url) => (url === EDITIONS ? { size: 2264, entries: [] } : { entries: url === page(800) ? [emma] : [] }));
    expect(await findPrintIsbn(classic)).toBe(SOFT);
    expect(asked()).toEqual([EDITIONS, page(200), page(400), page(600), page(800)]);
    ask.mockClear();
    ask.mockImplementation(async (url) => ({ size: 214, entries: url === EDITIONS ? [] : [emma] }));
    expect(await findPrintIsbn(classic)).toBe(SOFT);
    expect(asked()).toEqual([EDITIONS, page(200)]);
  });

  it("picks from what came when a later page doesn't, and says it doesn't know when that has none", async () => {
    vi.spyOn(console, "warn").mockImplementation(() => {});
    const without = (found: unknown[]) => async (url: string) => {
      if (url === page(400)) throw new Error("slow");
      return url === EDITIONS ? { size: 600, entries: found } : { entries: [] };
    };
    ask.mockImplementation(without([emma]));
    expect(await findPrintIsbn(classic)).toBe(SOFT);
    ask.mockImplementation(without([]));
    expect(await findPrintIsbn(classic)).toBeUndefined();
  });

  it("keeps a reader waiting for eight seconds at most, however many questions it takes", async () => {
    vi.useFakeTimers();
    const waits: number[] = [];
    ask.mockImplementation(async (url, options) => {
      waits.push(options?.timeoutMs ?? 0);
      vi.setSystemTime(Date.now() + 4000);
      return answers[url] ?? {};
    });
    expect(await findPrintIsbn(book)).toBe(SOFT);
    expect(waits).toEqual([5000, 4000]);
    vi.useRealTimers();
  });

  it("asks for the editions of the work the catalog names", async () => {
    expect(await findPrintIsbn({ ...book, open_library_id: "OL21745884W" })).toBe(SOFT);
    expect(asked()).toEqual([EDITIONS]);
  });

  it("finds the work through the ISBN when the catalog doesn't name it, or names something else", async () => {
    expect(await findPrintIsbn(book)).toBe(SOFT);
    expect(await findPrintIsbn({ ...book, open_library_id: "../search.json" })).toBe(SOFT);
    expect(asked()).toEqual([BY_ISBN, EDITIONS, BY_ISBN, EDITIONS]);
  });

  it("is none for a book Open Library doesn't know, and asks nothing about one with neither number", async () => {
    expect(await findPrintIsbn({ ...book, isbn13: SOFT })).toBeNull();
    ask.mockClear();
    expect(await findPrintIsbn({ ...book, isbn13: null })).toBeNull();
    expect(await findPrintIsbn({ ...book, isbn13: "no number" })).toBeNull();
    expect(ask).not.toHaveBeenCalled();
  });

  it("says it doesn't know when Open Library can't be reached", async () => {
    vi.spyOn(console, "warn").mockImplementation(() => {});
    ask.mockRejectedValue(new Error("slow"));
    expect(await findPrintIsbn(book)).toBeUndefined();
  });

  it("is switched off with PRINT_BOOK_LINKS=off", async () => {
    vi.stubEnv("PRINT_BOOK_LINKS", "off");
    expect(await findPrintIsbn(book)).toBeNull();
    expect(ask).not.toHaveBeenCalled();
  });
});

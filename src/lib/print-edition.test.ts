import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const ask = vi.fn<(url: string) => Promise<unknown>>();
vi.mock("@/lib/open-library", () => ({ openLibraryJson: (url: string) => ask(url) }));

import { findPrintIsbn } from "./print-edition";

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

describe("findPrintIsbn", () => {
  it("asks for the editions of the work the catalog names", async () => {
    expect(await findPrintIsbn({ ...book, open_library_id: "OL21745884W" })).toBe(SOFT);
    expect(ask.mock.calls).toEqual([[EDITIONS]]);
  });

  it("finds the work through the ISBN when the catalog doesn't name it, or names something else", async () => {
    expect(await findPrintIsbn(book)).toBe(SOFT);
    expect(await findPrintIsbn({ ...book, open_library_id: "../search.json" })).toBe(SOFT);
    expect(ask.mock.calls).toEqual([[BY_ISBN], [EDITIONS], [BY_ISBN], [EDITIONS]]);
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

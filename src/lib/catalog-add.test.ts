import { describe, expect, it, vi } from "vitest";
import { candidateSchema } from "./catalog-add";

vi.mock("server-only", () => ({}));

const empty = {
  subtitle: null, coverUrl: null, publishedYear: null, pageCount: null, isbn13: null, openLibraryId: null, googleBooksId: null,
};

describe("a book on its way into the catalog", () => {
  it("takes empty fields left out, as the iPhone app sends them, or sent as null", () => {
    const book = { title: "Jane Eyre", authors: ["Charlotte Brontë"] };
    expect(candidateSchema.parse(book)).toEqual({ ...book, ...empty });
    expect(candidateSchema.parse({ ...book, ...empty })).toEqual({ ...book, ...empty });
  });

  it("keeps only covers at an https address", () => {
    const cover = (coverUrl: string) => candidateSchema.parse({ title: "Jane Eyre", authors: [], coverUrl }).coverUrl;
    expect(cover("https://covers.openlibrary.org/b/id/1-L.jpg")).toBe("https://covers.openlibrary.org/b/id/1-L.jpg");
    expect(cover("http://example.com/1.jpg")).toBeNull();
    expect(cover("javascript:alert(1)")).toBeNull();
  });
});

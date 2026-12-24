import { describe, expect, it } from "vitest";
import { bookPageId, coverMorphName, pickCover, type CoverSpot } from "./cover-morph";

const HERE = "https://bookworms.live/shelf";
const BOOK = "0b6f3a52-7c1d-4e8a-9f20-3d5c1a7e9b44";

const spot = (over: Partial<CoverSpot> = {}): CoverSpot => ({ inLink: false, besideLink: false, onScreen: true, ...over });

describe("bookPageId", () => {
  it("reads the book from a link to its page", () => {
    expect(bookPageId(`/books/${BOOK}`, HERE)).toBe(BOOK);
    expect(bookPageId(`https://bookworms.live/books/${BOOK}`, HERE)).toBe(BOOK);
    expect(bookPageId(`/books/${BOOK}/`, HERE)).toBe(BOOK);
    expect(bookPageId(`/books/${BOOK}?from=search#people`, HERE)).toBe(BOOK);
    expect(bookPageId(`/books/${BOOK.toUpperCase()}`, HERE)).toBe(BOOK);
  });

  it("leaves pages under a book alone", () => {
    expect(bookPageId(`/books/${BOOK}/cover`, HERE)).toBeNull();
    expect(bookPageId(`/books/${BOOK}/details`, HERE)).toBeNull();
    expect(bookPageId(`/books/${BOOK}/share`, HERE)).toBeNull();
    expect(bookPageId("/books/add", HERE)).toBeNull();
  });

  it("leaves other pages and other sites alone", () => {
    expect(bookPageId("/shelf", HERE)).toBeNull();
    expect(bookPageId(`/authors/${BOOK}`, HERE)).toBeNull();
    expect(bookPageId(`https://example.com/books/${BOOK}`, HERE)).toBeNull();
    expect(bookPageId("not a link", "nowhere")).toBeNull();
  });
});

describe("coverMorphName", () => {
  it("is one name per book, safe as a CSS name", () => {
    expect(coverMorphName(BOOK)).toBe(`book-cover-${BOOK}`);
    expect(coverMorphName(BOOK)).toMatch(/^[a-z][a-z0-9-]*$/);
  });
});

describe("pickCover", () => {
  it("takes the cover inside the link that was clicked", () => {
    expect(pickCover([spot(), spot({ inLink: true }), spot({ besideLink: true })])).toBe(1);
  });

  it("takes the cover in the link's card when the link lies over it", () => {
    expect(pickCover([spot(), spot({ besideLink: true })])).toBe(1);
  });

  it("takes the book's only cover on screen for a link in words", () => {
    expect(pickCover([spot()])).toBe(0);
    expect(pickCover([spot({ onScreen: false }), spot()])).toBe(1);
  });

  it("does not guess between two covers of the book", () => {
    expect(pickCover([spot(), spot()])).toBeNull();
    expect(pickCover([spot({ besideLink: true }), spot({ besideLink: true })])).toBeNull();
  });

  it("leaves a cover that is out of sight where it is", () => {
    expect(pickCover([spot({ inLink: true, onScreen: false })])).toBeNull();
    expect(pickCover([])).toBeNull();
  });
});

import { describe, expect, it } from "vitest";
import type { BookCandidate } from "./book-search";
import { googleCover, hardcoverCover } from "./fallback-cover";

const book = { title: "Mistborn : the Wax and Wayne Series", authors: ["Brandon Sanderson"], isbn13: "9781250360830" };
const found = (over: Partial<BookCandidate>): BookCandidate => ({
  title: "Mistborn",
  subtitle: "The Wax and Wayne Series",
  authors: ["Brandon Sanderson"],
  coverUrl: "https://books.google.com/books/content?id=x&edge=curl&source=gbs_api",
  publishedYear: null,
  pageCount: null,
  isbn13: null,
  openLibraryId: null,
  googleBooksId: "x",
  ...over,
});

describe("covers from outside Open Library", () => {
  it("matches by ISBN, or by full title and author", () => {
    const url = "https://books.google.com/books/content?id=x&source=gbs_api";
    expect(googleCover([found({})], book)).toBe(url);
    expect(googleCover([found({ title: "Anything", authors: [], isbn13: book.isbn13 })], book)).toBe(url);
  });

  it("never takes a different book's picture", () => {
    // Another book in the same series.
    expect(googleCover([found({ subtitle: "The Final Empire" })], book)).toBeNull();
    expect(googleCover([found({ authors: ["Somebody Else"] })], book)).toBeNull();
    expect(googleCover([found({})], { ...book, authors: [] })).toBeNull();
    expect(googleCover([found({ coverUrl: "https://evil.example/x.jpg" })], book)).toBeNull();
    expect(googleCover([found({ coverUrl: null })], book)).toBeNull();
  });

  it("handles a Hardcover answer with no pictures", () => {
    expect(hardcoverCover([])).toBeNull();
    expect(hardcoverCover([{ image: null, book: null }, { image: null, book: { image: null } }])).toBeNull();
  });
});

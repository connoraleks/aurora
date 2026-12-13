import { describe, expect, it } from "vitest";
import { bookIdFromNext, bookPreviewTitle } from "./link-preview";

const ID = "3f2b8c1e-9a4d-4e7b-8c2a-1d5e6f7a8b9c";

describe("bookIdFromNext", () => {
  it("finds the book in a book-page redirect", () => {
    expect(bookIdFromNext(`/books/${ID}`)).toBe(ID);
    expect(bookIdFromNext(`/books/${ID}/?tab=chapters#x`)).toBe(ID);
  });
  it("ignores anything else", () => {
    expect(bookIdFromNext("/home")).toBeNull();
    expect(bookIdFromNext(`/books/${ID}/cover`)).toBeNull();
    expect(bookIdFromNext("/books/not-an-id")).toBeNull();
  });
});

describe("bookPreviewTitle", () => {
  it("names one or two authors, and shortens longer lists", () => {
    expect(bookPreviewTitle("The Lantern Keeper", ["Mara Ellison"])).toBe("The Lantern Keeper by Mara Ellison");
    expect(bookPreviewTitle("Hollow Pines", ["A. Reed", "J. Hale"])).toBe("Hollow Pines by A. Reed and J. Hale");
    expect(bookPreviewTitle("Anthology", ["A", "B", "C"])).toBe("Anthology by A and others");
    expect(bookPreviewTitle("Untitled", [])).toBe("Untitled");
  });
});

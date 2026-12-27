import { describe, expect, it } from "vitest";
import { bookCardTitle, bookIdFromPath, bookPreviewAuthors } from "./link-preview";

const ID = "3f2b8c1e-9a4d-4e7b-8c2a-1d5e6f7a8b9c";

describe("bookIdFromPath", () => {
  it("finds the book in a shared link", () => {
    expect(bookIdFromPath(`/books/${ID}`)).toBe(ID);
    expect(bookIdFromPath(`/books/${ID.toUpperCase()}/`)).toBe(ID);
  });
  it("ignores anything else, a book's inner pages too", () => {
    expect(bookIdFromPath("/home")).toBeNull();
    expect(bookIdFromPath(`/books/${ID}/cover`)).toBeNull();
    expect(bookIdFromPath("/books/add")).toBeNull();
  });
});

describe("the link's card", () => {
  it("names one or two authors, and shortens longer lists", () => {
    expect(bookPreviewAuthors(["Mara Ellison"])).toBe("Mara Ellison");
    expect(bookPreviewAuthors(["A. Reed", "J. Hale"])).toBe("A. Reed and J. Hale");
    expect(bookPreviewAuthors(["A", "B", "C"])).toBe("A and others");
    expect(bookPreviewAuthors([])).toBe("");
  });
  it("is titled with the book and the app", () => {
    expect(bookCardTitle("The Lantern Keeper")).toBe("The Lantern Keeper on Book Worms");
  });
});

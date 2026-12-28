import { describe, expect, it } from "vitest";
import { libraryPicks, PICKS_SHOWN } from "./add-to-shelf";

const book = (id: string, title: string, author = "Ada Whitcombe") => ({ id, book: { title, authors: [author] } });
const library = [book("a", "The Lantern Keeper"), book("b", "Salt Hours"), book("c", "Hollow Pines"), book("d", "Lantern Street")];
const none = new Set<string>();
const ids = (list: { id: string }[]) => list.map((e) => e.id);

// The same cases as ios/AuroraTests/AddToShelfTests.swift.
describe("your own books in Add books", () => {
  it("starts with the ones that aren't on the shelf", () => {
    expect(ids(libraryPicks("", library, { opened: new Set(["a"]), fromCatalog: none }))).toEqual(["b", "c", "d"]);
    // One letter isn't a search yet.
    expect(ids(libraryPicks(" s", library, { opened: new Set(["a"]), fromCatalog: none }))).toEqual(["b", "c", "d"]);
  });

  it("finds the ones already on it too", () => {
    expect(ids(libraryPicks("lantern", library, { opened: new Set(["a"]), fromCatalog: none }))).toEqual(["d", "a"]);
  });

  it("leaves a book just added from the catalog in its row there", () => {
    expect(ids(libraryPicks("", library, { opened: none, fromCatalog: new Set(["b"]) }))).toEqual(["a", "c", "d"]);
    expect(ids(libraryPicks("salt", library, { opened: none, fromCatalog: new Set(["b"]) }))).toEqual([]);
  });

  it("shows a screenful, not a whole library", () => {
    const many = Array.from({ length: 80 }, (_, i) => book(String(i), `Book ${i}`));
    expect(libraryPicks("", many, { opened: none, fromCatalog: none })).toHaveLength(PICKS_SHOWN);
  });
});

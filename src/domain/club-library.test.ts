import { describe, expect, it } from "vitest";
import { classicsToTry, clubReadLabel, editionsText, FREE_CLASSICS, freeBookLabel, openText, placesIn, placeText, yourPlaceText, type LibraryCopy } from "./club-library";

const copy = (over: Partial<LibraryCopy> = {}): LibraryCopy => ({ user_id: "me", book_id: "b", status: "reading", progress_percent: 42, rating: null, ...over });
const both = { ebook: true, audiobook: true };
const ebook = { ebook: true, audiobook: false };
const audio = { ebook: false, audiobook: true };

// The same cases as ios/AuroraTests/ClubLibraryTests.swift.
describe("the club library", () => {
  it("says what a free book can be had as", () => {
    expect([both, ebook, audio].map(editionsText)).toEqual(["Ebook and audiobook", "Ebook", "Audiobook"]);
    expect([both, ebook, audio].map(openText)).toEqual(["Read or listen", "Read", "Listen"]);
  });

  it("labels the club's book with your place, else how you'd open it", () => {
    expect(clubReadLabel("Dune", copy()).second).toEqual({ kind: "progress", percent: 42 });
    expect(clubReadLabel("Dune", copy({ status: "finished", rating: 9 })).second).toEqual({ kind: "stars", rating: 9 });
    expect(clubReadLabel("Dune", copy({ status: "finished" })).second).toEqual({ kind: "text", text: "You finished it" });
    expect(clubReadLabel("Dune", copy({ status: "did_not_finish" })).second).toEqual({ kind: "text", text: "You put it down" });
    expect(clubReadLabel("Dune", null).second).toEqual({ kind: "text", text: "Get a copy" });
    expect(clubReadLabel("Dune", copy({ status: "want_to_read" })).second).toEqual({ kind: "text", text: "Get a copy" });
    expect(clubReadLabel("Dune", null, undefined, true).second).toEqual({ kind: "text", text: "Borrow" });
    expect(clubReadLabel("Dune", null, ebook, true).second).toEqual({ kind: "text", text: "Read" });
    expect(clubReadLabel("Dune", null, audio)).toEqual({ number: null, title: "Dune", second: { kind: "text", text: "Listen" }, end: null });
  });

  it("labels a free book with your place, else who is reading it, else how it opens", () => {
    expect(freeBookLabel("Emma", copy({ progress_percent: 8 }), ["Ana Ruiz"], both).second).toEqual({ kind: "progress", percent: 8 });
    expect(freeBookLabel("Emma", null, ["Priya Shah"], both).second).toEqual({ kind: "text", text: "Priya is reading" });
    expect(freeBookLabel("Emma", null, ["Priya Shah", "Leo", "Ana"], both).second).toEqual({ kind: "text", text: "3 reading it" });
    expect(freeBookLabel("Emma", null, [], both).second).toEqual({ kind: "text", text: "Read or listen" });
  });

  it("lists who is where in a book, furthest first", () => {
    const copies = [
      copy({ user_id: "leo", progress_percent: 12.6 }),
      copy({ user_id: "ana", status: "finished", progress_percent: 100 }),
      copy({ user_id: "priya", progress_percent: 99.9 }),
      copy({ user_id: "maya", status: "want_to_read", progress_percent: 0 }),
      copy({ user_id: "leo", book_id: "other", progress_percent: 80 }),
    ];
    expect(placesIn("b", copies).map((c) => [c.user_id, placeText(c)])).toEqual([
      ["ana", "Finished"],
      ["priya", "99%"],
      ["leo", "12%"],
    ]);
  });

  it("says where you are in words", () => {
    expect(yourPlaceText(copy())).toBe("You're at 42%");
    expect(yourPlaceText(copy({ status: "finished" }))).toBe("You finished it");
    expect(yourPlaceText(copy({ status: "want_to_read" }))).toBeNull();
    expect(yourPlaceText(null)).toBeNull();
  });

  it("suggests classics that aren't in the library yet", () => {
    expect(classicsToTry([], 2).map((c) => c.title)).toEqual(["The Secret Garden", "The Adventures of Sherlock Holmes"]);
    expect(classicsToTry(["Secret Garden: Illustrated", "Frankenstein"], 3).map((c) => c.title)).toEqual([
      "The Adventures of Sherlock Holmes",
      "Alice's Adventures in Wonderland",
      "Pride and Prejudice",
    ]);
    expect(classicsToTry(FREE_CLASSICS.map((c) => c.title))).toEqual([]);
  });
});

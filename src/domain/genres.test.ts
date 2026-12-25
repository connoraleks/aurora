import { describe, expect, it } from "vitest";
import { genreLookupQueries, genreOf, GENRES, needsGenreLookup, slugsForGenres } from "./genres";

describe("a copy's genre", () => {
  it("is the reader's own pick, else the catalog's best fit, else Graphic novels for a comic", () => {
    expect(genreOf({ genre: "horror", book: { subjects: ["fantasy"] } })).toBe("horror");
    expect(genreOf({ genre: null, book: { subjects: ["fantasy", "adventure"] } })).toBe("fantasy");
    expect(genreOf({ book: { subjects: [], comic_kind: "issue" } })).toBe("graphic-novels");
    expect(genreOf({ book: { subjects: ["memoir"], comic_kind: "graphic_novel" } })).toBe("memoir");
    expect(genreOf({ book: {} })).toBeNull();
  });

  it("ignores slugs that aren't in the list", () => {
    expect(genreOf({ genre: "vibes", book: { subjects: ["steampunk", "mystery"] } })).toBe("mystery");
    expect(genreOf({ genre: "vibes", book: { subjects: ["steampunk"] } })).toBeNull();
  });

  it("has one slug per genre", () => {
    expect(new Set(GENRES.map((g) => g.slug)).size).toBe(GENRES.length);
  });
});

describe("looking a book's genres up", () => {
  const le = { title: 'A Wizard of "Earthsea"', authors: ["Ursula K. Le Guin", "Someone Else"] };

  it("asks for the Open Library work when we know it", () => {
    expect(genreLookupQueries({ ...le, open_library_id: "OL59863W", isbn13: "9780547773742" })).toEqual(["key:/works/OL59863W"]);
  });

  it("otherwise tries the ISBN, then the title and first author", () => {
    expect(genreLookupQueries({ ...le, isbn13: "9780547773742", open_library_id: "not-a-work" })).toEqual([
      "isbn:9780547773742",
      'title:"A Wizard of  Earthsea" author:"Ursula K. Le Guin"',
    ]);
    expect(genreLookupQueries({ title: "Beowulf", authors: [], isbn13: "12" })).toEqual(['title:"Beowulf"']);
  });

  it("is only needed for a book the catalog was never asked about", () => {
    expect(needsGenreLookup({ subjects: [], subjects_checked_at: null })).toBe(true);
    expect(needsGenreLookup({})).toBe(true);
    expect(needsGenreLookup({ subjects: ["fantasy"], subjects_checked_at: null })).toBe(false);
    expect(needsGenreLookup({ subjects: [], subjects_checked_at: "2026-12-01T00:00:00Z" })).toBe(false);
    expect(needsGenreLookup({ subjects: [], comic_kind: "issue" })).toBe(false);
  });
});

describe("slugsForGenres", () => {
  it("finds the genres people pick on their profile, in any case, and leaves out their own words", () => {
    expect(slugsForGenres(["Science fiction", "memoir", "Cozy fantasy", "Fantasy"])).toEqual(["fantasy", "science-fiction", "memoir"]);
    expect(slugsForGenres([])).toEqual([]);
  });
});

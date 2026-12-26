import { describe, expect, it } from "vitest";
import { genreLookupQueries, genreOf, GENRES, genresFromSubjects, needsGenreLookup, slugsForGenres } from "./genres";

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

// Real subject lists from Open Library (2026-12-26), shortened where a line says so.
describe("genres from a list every edition shares", () => {
  const timeMachine = [
    "Self-experimentation in medicine in fiction", "Fiction", "Time travel in fiction", "Dystopias in fiction", "Literature",
    "Scientists", "Classic Literature", "Open Library Staff Picks", "Scientists in fiction", "Space warfare",
    "Self-experimentation in medicine", "open_syllabus_project", "English Science fiction", "Dystopias", "Time travel",
    "Science fiction", "Animal experimentation in fiction", "Juvenile fiction", "Comic and Graphic Books",
    "Animal experimentation", "Space warfare in fiction", "Graphic novels", "Comics & Graphic Novels", "General",
    "FICTION / Classics", "Movie novels", "FICTION / Science Fiction / Time Travel", "Science fiction time travel",
    "Children's fiction", "Time travel, fiction", "Fiction, science fiction, general", "Fiction, dystopian",
    "Cartoons and comics", "Comics & graphic novels, science fiction", "Comics & graphic novels, literary",
    "Comic books, strips", "Time travel -- Fiction",
  ];
  const watchmen = [
    "Watchmen (Comic strip)", "Graphic novels", "Comic books, strips", "New York Times bestseller",
    "nyt:paperback_graphic_books=2009-03-15", "Comics & graphic novels, science fiction", "Superheroes", "Crimes against",
    "Comics & graphic novels, superheroes", "Good and evil", "Fiction",
  ];
  // Fun Home names its form early, then only now and then.
  const funHome = [
    "Cartoonists", "Graphic novels", "Comic books, strips", "Closeted gays", "Biography",
    ...Array<string>(14).fill("Family relationships"), "Comics & graphic novels, nonfiction, general", "LGBTQ graphic novels",
    ...Array<string>(24).fill("Family relationships"),
  ];
  const hyperion = [
    "American Science fiction", "Hugo Award Winner", "award:hugo_award=1990", "award:hugo_award=novel", "Ciencia-ficcio n.",
    "Long Now Manual for Civilization", "Fiction, science fiction, action & adventure", "Extraterrestrial beings",
    "Pilgrims and pilgrimages", "Interplanetary voyages", "Fiction", "Drama", "Future life", "Life on other planets", "Jesuits",
    "Space colonies", "Good and evil", "Fiction, science fiction, general", "Imaginary places, fiction",
    "Science-fiction américaine", "Littérature américaine",
  ];
  const earnest = [
    "British and irish drama (dramatic works by one author)", "English life", "Readers", "etiquette", "manners",
    "Children's fiction", "Youth, fiction", "Drama", "Foundlings", "Identity (Psychology)", "Classic Literature", "Comedias",
    "English drama", "English drama (Comedy)", ...Array<string>(23).fill("Social life and customs"), "Drama (dramatic works by one author)",
    ...Array<string>(6).fill("Marriage"),
  ];

  it("doesn't call a novel a graphic novel because a comic was made of it", () => {
    const genres = genresFromSubjects(timeMachine, GENRES.length);
    expect(genres).not.toContain("graphic-novels");
    expect(genresFromSubjects(timeMachine).slice(0, 2)).toEqual(["science-fiction", "dystopian"]);
  });

  it("doesn't take one early mention of comics in a long list for a comic", () => {
    // The Call of the Wild: one in 80, seventh from the top.
    const wild = [...Array<string>(6).fill("Dogs"), "Graphic novels", ...Array<string>(73).fill("Adventure stories")];
    expect(genresFromSubjects(wild)).toEqual(["adventure"]);
  });

  it("still knows a real graphic novel", () => {
    expect(genresFromSubjects(watchmen)[0]).toBe("graphic-novels");
    expect(genresFromSubjects(funHome)).toContain("graphic-novels");
  });

  it("calls a play a play, and not a novel with a stage version", () => {
    expect(genresFromSubjects(hyperion, GENRES.length)).toEqual(["science-fiction", "adventure"]);
    expect(genresFromSubjects(earnest)).toContain("plays");
  });

  it("knows travel writing from time travel and space travel", () => {
    expect(genresFromSubjects(timeMachine, GENRES.length)).not.toContain("travel");
    expect(genresFromSubjects(["Science fiction", "Space Travel", "Ocean travel", "Travel, fiction"])).toEqual(["science-fiction"]);
    expect(genresFromSubjects(["Description and travel", "Humour", "Travel", "Australia, description and travel"])[0]).toBe("travel");
  });

  it("knows a business book from corporate spying", () => {
    expect(genresFromSubjects(["Business intelligence", "Business intelligence--fiction"])).toEqual([]);
    expect(genresFromSubjects(["Business", "Success in business"])).toEqual(["business"]);
  });
});

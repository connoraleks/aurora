import { describe, expect, it } from "vitest";
import type { OpenLibraryWork } from "./discovery";
import {
  canPick,
  finalPicks,
  parseStoredPicks,
  pickMatches,
  picksPrompt,
  sharedShelf,
  storedPick,
  type PicksShelfEntry,
  type StoredPick,
} from "./picks";

const entry = (title: string, author: string, status: string, rating: number | null, moods: string[] = []) =>
  ({ title, authors: [author], status, rating, moods }) satisfies PicksShelfEntry;

const work = (title: string, author: string, id = "OL1W"): OpenLibraryWork => ({
  candidate: {
    title,
    subtitle: null,
    authors: [author],
    coverUrl: null,
    publishedYear: 2020,
    pageCount: 320,
    isbn13: null,
    openLibraryId: id,
    googleBooksId: null,
  },
  rating: { average: 4.1, count: 200, source: "Open Library" },
  wantToRead: 900,
  genres: ["fantasy"],
});

describe("picksPrompt", () => {
  const prompt = picksPrompt({
    shelf: [
      entry("Piranesi", "Susanna Clarke", "finished", 10, ["mysterious", "reflective"]),
      entry("The Night Circus", "Erin Morgenstern", "finished", 8, ["mysterious"]),
      entry("Dune", "Frank Herbert", "finished", 6),
      entry("Gone Girl", "Gillian Flynn", "finished", null),
      entry("Twilight", "Stephenie Meyer", "finished", 3),
      entry("Ulysses", "James Joyce", "did_not_finish", null),
      entry("Circe", "Madeline Miller", "want_to_read", null),
    ],
    turnedDown: [{ title: "It", authors: ["Stephen King"], reason: "length" }],
    taste: { genres: ["fantasy"], avoidGenres: ["horror"], maxPages: 500 },
  });

  it("sorts the shelf into loved, liked, unrated, disliked and gave up", () => {
    expect(prompt).toContain(
      "Loved (4★ or more):\n- Piranesi — Susanna Clarke (5★)\n- The Night Circus — Erin Morgenstern (4★)",
    );
    expect(prompt).toContain("Liked:\n- Dune — Frank Herbert (3★)");
    expect(prompt).toContain("Finished, no rating:\n- Gone Girl — Gillian Flynn");
    expect(prompt).toContain("Disliked (2★ or less):\n- Twilight — Stephenie Meyer (1.5★)");
    expect(prompt).toContain("Gave up on:\n- Ulysses — James Joyce");
    expect(prompt).toContain("- Circe — Madeline Miller");
    expect(prompt).toContain("- It — Stephen King (too long)");
    expect(prompt).toContain("Moods they often tag books they liked: mysterious, reflective");
    expect(prompt).toContain("Genres to avoid: Horror");
    expect(prompt).toContain("Length limit: 500 pages");
  });

  it("wraps the lists as data", () => {
    expect(prompt.startsWith("<reader_lists>")).toBe(true);
    expect(prompt.endsWith("</reader_lists>")).toBe(true);
  });

  it("waits for three finished books", () => {
    expect(canPick([{ status: "finished" }, { status: "finished" }, { status: "want_to_read" }])).toBe(false);
    expect(canPick([{ status: "finished" }, { status: "finished" }, { status: "finished" }])).toBe(true);
  });

  it("never goes by a book the reader keeps private", () => {
    const shelf = [
      { ...entry("Dune", "Frank Herbert", "finished", 9), private: false },
      { ...entry("A Secret Book", "An Author", "finished", 10), private: true },
      // Before the column existed: shared.
      { ...entry("Emma", "Jane Austen", "finished", 8), private: null },
    ];
    const shared = sharedShelf(shelf);
    expect(shared.map((e) => e.title)).toEqual(["Dune", "Emma"]);
    expect(picksPrompt({ shelf: shared, turnedDown: [], taste: { genres: [], avoidGenres: [], maxPages: null } })).not.toContain("A Secret Book");
    // Two shared finished books aren't enough to go on, whatever is private.
    expect(canPick(shared)).toBe(false);
  });
});

describe("checking picks", () => {
  it("matches on title and author surname, tolerating subtitles", () => {
    const pick = { title: "Jonathan Strange & Mr Norrell", author: "Susanna Clarke", why: "x" };
    expect(pickMatches(pick, work("Jonathan Strange & Mr Norrell: A Novel", "Susanna Clarke"))).toBe(true);
    expect(pickMatches(pick, work("Jonathan Strange & Mr Norrell", "Someone Else"))).toBe(false);
    expect(
      pickMatches(
        { title: "The Sea", author: "John Banville", why: "x" },
        work("The Sea of Tranquility", "John Banville"),
      ),
    ).toBe(false);
  });

  it("keeps new books, one per author, at most ten", () => {
    const p = (title: string, author: string, id: string): StoredPick =>
      storedPick({ title, author, why: "  Lyrical   and strange.  " }, work(title, author, id));
    const picks = [
      p("Piranesi", "Susanna Clarke", "OL1W"),
      p("The Starless Sea", "Erin Morgenstern", "OL2W"),
      p("The Night Circus", "Erin Morgenstern", "OL3W"),
      ...Array.from({ length: 12 }, (_, i) => p(`Book ${i}`, `Author ${i}`, `OL${10 + i}W`)),
    ];
    const kept = finalPicks(picks, new Set(["ol:OL1W"]));
    expect(kept.map((k) => k.title).slice(0, 2)).toEqual(["The Starless Sea", "Book 0"]);
    expect(kept).toHaveLength(10);
    expect(kept[0].why).toBe("Lyrical and strange.");
  });

  it("reads stored picks defensively", () => {
    const good = storedPick(
      { title: "Piranesi", author: "Susanna Clarke", why: "Strange" },
      work("Piranesi", "Susanna Clarke"),
    );
    expect(parseStoredPicks([good, { title: 3 }, null])).toEqual([good]);
    expect(parseStoredPicks({})).toEqual([]);
  });
});

import { describe, expect, it } from "vitest";
import { authorOfTop, authorScore, foundScore, personScore, topResults, withAuthorOfTop, type TopGroup } from "./top-results";

const group = (kind: TopGroup<string>["kind"], ...entries: [string, number, boolean?][]): TopGroup<string> => ({
  kind,
  entries: entries.map(([item, score, own]) => ({ item, score, own })),
});

describe("topResults", () => {
  it("leads with the best of each kind, best fit first, then the rest", () => {
    expect(
      topResults([
        group("book", ["Dune Messiah", 3], ["Dune: House Atreides", 3], ["The Road to Dune", 2]),
        group("series", ["Dune (series)", 4], ["Legends of Dune", 2]),
        group("library", ["Dune", 4, true], ["Children of Dune", 2, true]),
        group("author", ["Frank Herbert", 2]),
      ]),
    ).toEqual(["Dune", "Dune (series)", "Dune Messiah", "Frank Herbert", "Dune: House Atreides", "Children of Dune", "Legends of Dune", "The Road to Dune"]);
  });

  it("puts an author before their books when you typed their name", () => {
    expect(
      topResults([
        group("library", ["Misery", 1, true]),
        group("book", ["The Stand", 1], ["It", 1]),
        group("author", ["Stephen King", 4]),
      ]),
    ).toEqual(["Stephen King", "Misery", "The Stand", "It"]);
  });

  it("puts what's yours before a stranger that fits as well", () => {
    expect(topResults([group("series", ["Import Tuners", 3]), group("place", ["Import from Goodreads and more", 3, true])])).toEqual(["Import from Goodreads and more", "Import Tuners"]);
  });

  it("keeps each kind's own order and takes only the first few of it", () => {
    const many = Array.from({ length: 12 }, (_, i) => [`Book ${i}`, i === 3 ? 4 : 1] as [string, number]);
    expect(topResults([group("book", ...many), group("place", ["A", 1], ["B", 1], ["C", 1])])).toEqual([...many.slice(0, 8).map(([t]) => t), "A", "B"]);
    expect(topResults([group("book")])).toEqual([]);
  });
});

describe("foundScore", () => {
  it("takes the catalog's word for a match it can't see", () => {
    expect(foundScore("dune", "Dune")).toBe(4);
    expect(foundScore("9780441013593", "Dune")).toBe(1);
  });
});

describe("authorScore", () => {
  const author = (name: string, reads = 0, libraryCount = 0) => ({ name, reads, libraryCount });
  it("counts a last name typed on its own like the start of a title", () => {
    expect(authorScore("tolkien", author("J.R.R. Tolkien", 90_000))).toBe(3);
    expect(authorScore("le guin", author("Ursula K. Le Guin", 20_000))).toBe(3);
    expect(authorScore("stephen king", author("Stephen King", 90_000))).toBe(4);
    expect(authorScore("step", author("Stephen King", 90_000))).toBe(3);
  });
  it("keeps a namesake nobody reads behind, unless you have their books or typed the whole name", () => {
    expect(authorScore("dune", author("J. Dune", 12))).toBe(1);
    expect(authorScore("dune", author("J. Dune", 12, 1))).toBe(3);
    expect(authorScore("jane dune", author("Jane Dune", 12))).toBe(4);
  });
});

describe("personScore", () => {
  it("goes by the name or the username", () => {
    const person = { display_name: "Maya Ortiz", username: "bookish_maya" };
    expect(personScore("maya", person)).toBe(3);
    expect(personScore("@bookish_maya", person)).toBe(4);
    expect(personScore("zzz", person)).toBe(1);
  });
});

describe("authorOfTop", () => {
  const titles = [
    { score: 3, author: "Brian Herbert" },
    { score: 4, author: "Frank Herbert" },
  ];
  it("offers the author of the best title when no author fits", () => {
    expect(authorOfTop([], titles)).toBe("Frank Herbert");
    expect(authorOfTop([{ item: { name: "J. Dune" }, score: 1 }], titles)).toBe("Frank Herbert");
  });
  it("offers nobody when an author fits, or no title starts that way", () => {
    expect(authorOfTop([{ item: { name: "Stephen King" }, score: 3 }], titles)).toBeNull();
    expect(authorOfTop([], [{ score: 2, author: "Frank Herbert" }])).toBeNull();
    expect(authorOfTop([], [{ score: 4, author: null }])).toBeNull();
  });
  it("puts them first, once", () => {
    const list = [
      { item: { name: "J. Dune" }, score: 1 },
      { item: { name: "Frank Herbert" }, score: 1 },
    ];
    expect(withAuthorOfTop(list, "frank herbert", (name) => ({ name })).map((a) => [a.item.name, a.score])).toEqual([
      ["Frank Herbert", 2],
      ["J. Dune", 1],
    ]);
    expect(withAuthorOfTop(list, null, (name) => ({ name }))).toHaveLength(2);
  });
});

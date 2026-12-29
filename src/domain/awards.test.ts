import { describe, expect, it } from "vitest";
import {
  newestOf,
  AWARDS,
  AWARD_CATEGORIES,
  awardHref,
  awardLine,
  awardsForReader,
  awardYears,
  decadesOf,
  noWinner,
  readLine,
  winnersRead,
  type AwardFile,
} from "@/domain/awards";
import { keysFor } from "@/domain/discovery";
import { GENRES } from "@/domain/genres";
import lists from "@/data/awards/lists.json";

const files = lists as unknown as Record<string, AwardFile>;
const file: AwardFile = {
  fiction: {
    "2009": { won: [["Olive Kitteridge", "Elizabeth Strout", "OL1W"]], up: [] },
    "2012": { won: [], up: [["Train Dreams", "Denis Johnson", "OL2W"]] },
    "2023": { won: [["Demon Copperhead", "Barbara Kingsolver", "OL3W"], ["Trust", ["Hernan Diaz"], "not an id"]], up: [] },
  },
};
const names = (picks: ReturnType<typeof awardsForReader>) => picks.map((p) => `${p.award.slug}/${p.category.slug}`);
const pulitzer = AWARDS[0];

describe("award lists", () => {
  it("reads a year's winners first, newest year first, with a bad work id left out", () => {
    const years = awardYears(file, "fiction");
    expect(years.map((y) => y.year)).toEqual([2023, 2012, 2009]);
    expect(years[0].entries.map((e) => [e.title, e.authors, e.won, e.workId])).toEqual([
      ["Demon Copperhead", ["Barbara Kingsolver"], true, "OL3W"],
      ["Trust", ["Hernan Diaz"], true, null],
    ]);
    expect(years.map(noWinner)).toEqual([false, true, false]);
    expect(decadesOf(years)).toEqual([2020, 2010, 2000]);
    expect(awardYears(file, "poetry")).toEqual([]);
  });

  it("counts the winners somebody has read, by work or by title and author", () => {
    const read = new Set([...keysFor("OL1W", "Another title", []), ...keysFor(null, "Trust", ["Hernan Diaz"]), ...keysFor("OL2W", "Train Dreams", [])]);
    expect(winnersRead(awardYears(file, "fiction"), read)).toEqual({ read: 2, total: 3 });
    expect(readLine({ read: 2, total: 3 })).toBe("You've read 2 of 3 winners");
  });
});

describe("award words and links", () => {
  it("says what a book won, short on a card and in full on its page", () => {
    const [fiction] = pulitzer.categories;
    expect(awardLine(pulitzer, fiction, 2025, true, "short")).toBe("Won the Pulitzer, 2025");
    expect(awardLine(pulitzer, fiction, 2025, false, "full")).toBe("Finalist for the Pulitzer Prize for Fiction, 2025");
  });

  it("links to a category, a decade or all the winners", () => {
    expect(awardHref("booker")).toBe("/shelf/discover/awards/booker");
    expect(awardHref("pulitzer", { category: "history", decade: 1990 })).toBe("/shelf/discover/awards/pulitzer?category=history&decade=1990");
    expect(awardHref("pulitzer", { view: "winners", decade: 1990 })).toBe("/shelf/discover/awards/pulitzer?view=winners");
  });
});

describe("awards for a reader", () => {
  it("takes turns between genres and always has the Pulitzer for fiction", () => {
    expect(names(awardsForReader(["fantasy", "horror"], null))).toEqual(["hugo/novel", "bram-stoker/novel", "nebula/novel", "pulitzer/fiction"]);
  });

  it("offers the best known ones to somebody with no genres, and only a picked genre's", () => {
    expect(names(awardsForReader([], null))).toEqual(["pulitzer/fiction", "national-book-award/fiction", "booker/fiction"]);
    expect(names(awardsForReader(["fantasy"], "poetry"))).toEqual(["pulitzer/poetry"]);
    expect(names(awardsForReader(["fantasy"], "romance"))).toEqual([]);
  });

  it("skips an award without a list", () => {
    expect(names(awardsForReader(["fantasy"], null, (award) => award !== "hugo"))).not.toContain("hugo/novel");
  });

  it("only names genres the app has", () => {
    const known = new Set(GENRES.map((g) => g.slug));
    for (const { category } of AWARD_CATEGORIES) for (const g of category.genres) expect(known, `${category.prize}: ${g}`).toContain(g);
  });
});

describe("the newest year of a reader's awards", () => {
  const pick = (award: string, category: string) => AWARD_CATEGORIES.find((x) => x.award.slug === award && x.category.slug === category)!;
  const book = (title: string, won: boolean) => ({ title, authors: ["A Writer"], won, workId: null });
  const list = (award: string) =>
    award === "hugo"
      ? [{ year: 2026, entries: [book("Both", true), book("Third", false)] }, { year: 2025, entries: [book("Older", true)] }]
      : award === "nebula"
        ? [{ year: 2025, entries: [book("Best", true), book("Both", false)] }]
        : [];

  it("is everybody on those lists, winners first, a book of two awards once with both", () => {
    expect(newestOf([pick("hugo", "novel"), pick("nebula", "novel"), pick("edgar", "novel")], list).map((b) => [b.entry.title, b.entry.won, b.reason])).toEqual([
      ["Both", true, "Won the Hugo, 2026 · Finalist for the Nebula, 2025"],
      ["Best", true, "Won the Nebula, 2025"],
      ["Third", false, "Finalist for the Hugo, 2026"],
    ]);
  });
});

describe("the lists we ship", () => {
  const every = AWARD_CATEGORIES.map(({ award, category }) => ({ name: `${award.slug}/${category.slug}`, category, years: awardYears(files[award.slug] ?? {}, category.slug) }));

  it("has every award on the page, and none the page doesn't know", () => {
    for (const { name, years } of every) expect(years.length, name).toBeGreaterThan(0);
    const known = new Set(every.map((e) => e.name));
    for (const [award, categories] of Object.entries(files)) for (const c of Object.keys(categories)) expect(known).toContain(`${award}/${c}`);
  });

  it.each(every)("$name: real years, a title and an author on every book, no book twice in a year", ({ years }) => {
    for (const { year, entries } of years) {
      expect(year).toBeGreaterThan(1900);
      for (const e of entries) {
        expect(e.title.trim(), String(year)).toBe(e.title);
        expect(e.title, String(year)).not.toMatch(/^$|\[\w{1,3}\]|\n|&amp;/); // footnote marks
        expect(e.authors.length, `${year}: ${e.title}`).toBeGreaterThan(0);
        for (const a of e.authors) expect(a, `${year}: ${e.title}`).toMatch(/^[^[\]()]{2,60}$/);
      }
      const titles = entries.map((e) => `${e.title}|${e.authors.join()}`);
      expect(new Set(titles).size, String(year)).toBe(titles.length);
      const works = entries.flatMap((e) => e.workId ?? []);
      expect(new Set(works).size, `${year}: one work for two books`).toBe(works.length);
    }
  });

  it("knows the Pulitzers for fiction", () => {
    const years = awardYears(files.pulitzer, "fiction");
    const won = (year: number) => years.find((y) => y.year === year)?.entries.filter((e) => e.won).map((e) => e.title);
    expect(won(1961)).toEqual(["To Kill a Mockingbird"]);
    expect(won(2023)).toEqual(["Demon Copperhead", "Trust"]);
    expect(won(2012)).toEqual([]);
    expect(won(2025)).toEqual(["James"]);
  });

  it("finds most books at Open Library, which is where their covers come from", () => {
    const all = every.flatMap((e) => e.years.flatMap((y) => y.entries));
    expect(all.filter((e) => e.workId).length / all.length).toBeGreaterThan(0.9);
  });
});

import { describe, expect, it } from "vitest";
import { bookcaseSections, sortEntries, type BookcaseEntry } from "./bookcase";
import { parseSeriesFix, seriesEdit, seriesGenres, seriesOf, seriesShelves, titleSeries, withTitleSeries } from "./series-shelf";

let n = 0;
function entry(
  title: string,
  opts: Partial<BookcaseEntry> & {
    catalog?: { name: string; position?: number; count?: number };
    subtitle?: string;
  } = {},
): BookcaseEntry {
  n += 1;
  return {
    id: opts.id ?? `e${n}`,
    status: opts.status ?? "want_to_read",
    rating: null,
    finished_on: null,
    updated_at: opts.updated_at ?? `2026-12-0${(n % 9) + 1}T00:00:00Z`,
    progress_percent: opts.progress_percent ?? 0,
    series_name: opts.series_name,
    series_position: opts.series_position,
    book: {
      title,
      authors: ["A"],
      subtitle: opts.subtitle ?? null,
      series_name: opts.catalog?.name ?? null,
      series_position: opts.catalog?.position ?? null,
      series_count: opts.catalog?.count ?? null,
    },
  };
}

describe("seriesOf", () => {
  it("prefers the reader's fix, then the catalog, then the title", () => {
    expect(
      seriesOf(entry("Oathbringer", { catalog: { name: "The Stormlight Archive", position: 3, count: 5 } })),
    ).toMatchObject({
      name: "The Stormlight Archive",
      position: 3,
      count: 5,
    });
    expect(seriesOf(entry("Mistborn #2"))).toMatchObject({ name: "Mistborn", position: 2, confirmed: false });
    expect(seriesOf(entry("Mistborn #2", { series_name: "" }))).toBeNull();
    expect(seriesOf(entry("Some Book", { series_name: "Cosmere", series_position: "4.00" }))).toMatchObject({
      name: "Cosmere",
      position: 4,
    });
    expect(seriesOf(entry("A Standalone"))).toBeNull();
  });

  it("keeps the catalog number and count when the fix names the same series", () => {
    const e = entry("Oathbringer", {
      series_name: "Stormlight Archive",
      catalog: { name: "The Stormlight Archive", position: 3, count: 5 },
    });
    expect(seriesOf(e)).toMatchObject({ name: "Stormlight Archive", position: 3, count: 5 });
  });
});

describe("seriesShelves", () => {
  it("groups a series in reading order with a next-up line, and keeps the rest", () => {
    const sa = (title: string, position: number, extra: Partial<BookcaseEntry> = {}) =>
      entry(title, { catalog: { name: "The Stormlight Archive", position, count: 5 }, ...extra });
    const { series, standalone } = seriesShelves(
      [
        sa("Oathbringer", 3, { status: "reading", progress_percent: 40 }),
        sa("The Way of Kings", 1, { status: "finished" }),
        entry("Words of Radiance (The Stormlight Archive, #2)", { status: "finished" }),
        entry("Dune"),
      ],
      {
        stormlightarchive: [
          { id: "b4", title: "Rhythm of War", cover_url: null, position: 4 },
          { id: "b1", title: "The Way of Kings", cover_url: null, position: 1 },
        ],
      },
    );
    expect(series).toHaveLength(1);
    expect(series[0].name).toBe("The Stormlight Archive");
    expect(series[0].entries.map((e) => e.book.title)).toEqual([
      "The Way of Kings",
      "Words of Radiance (The Stormlight Archive, #2)",
      "Oathbringer",
    ]);
    expect(series[0].missing.map((m) => m.title)).toEqual(["Rhythm of War"]);
    expect(series[0].summary).toBe("2 of 5 read · Reading Oathbringer (40%)");
    expect(standalone.map((e) => e.book.title)).toEqual(["Dune"]);
  });

  it("says what's next, and when a series is done", () => {
    const m = (title: string, position: number, status: BookcaseEntry["status"]) =>
      entry(title, { status, catalog: { name: "Mistborn", position, count: 3 } });
    expect(
      seriesShelves([m("The Final Empire", 1, "finished"), m("The Well of Ascension", 2, "want_to_read")]).series[0]
        .summary,
    ).toBe("1 of 3 read · Next up: #2 The Well of Ascension");
    expect(
      seriesShelves([
        m("The Final Empire", 1, "finished"),
        m("The Well of Ascension", 2, "finished"),
        m("The Hero of Ages", 3, "finished"),
      ]).series[0].summary,
    ).toBe("3 of 3 read · Series finished");
  });

  it("puts a series being read first", () => {
    const { series } = seriesShelves([
      entry("Mistborn #1", { status: "finished", updated_at: "2026-12-10T00:00:00Z" }),
      entry("Dune #2", { status: "reading", updated_at: "2026-01-01T00:00:00Z" }),
    ]);
    expect(series.map((s) => s.name)).toEqual(["Dune", "Mistborn"]);
  });
});

describe("bookcaseSections by series", () => {
  it("adds a Not in a series shelf so nothing is hidden", () => {
    const sections = bookcaseSections([entry("Mistborn #1"), entry("Dune")], "series");
    expect(sections.map((s) => s.title)).toEqual(["Mistborn", "Not in a series"]);
    expect(sections[0].series?.summary).toBe("0 of 1 read · Next up: #1 Mistborn #1");
  });

  it("sorts a custom shelf by series then number", () => {
    const list = [entry("Zed"), entry("Mistborn #2"), entry("Mistborn #1"), entry("Apple")];
    expect(sortEntries(list, "series").map((e) => e.book.title)).toEqual([
      "Mistborn #1",
      "Mistborn #2",
      "Apple",
      "Zed",
    ]);
  });
});

describe("parseSeriesFix", () => {
  it("reads the form", () => {
    expect(parseSeriesFix({ mode: "set", name: "  The  Expanse ", position: "#3" })).toEqual({
      series_name: "The Expanse",
      series_position: 3,
    });
    expect(parseSeriesFix({ mode: "set", name: "Discworld", position: "" })).toEqual({
      series_name: "Discworld",
      series_position: null,
    });
    expect(parseSeriesFix({ mode: "none" })).toEqual({ series_name: "", series_position: null });
    expect(parseSeriesFix({ mode: "reset" })).toEqual({ series_name: null, series_position: null });
    expect(parseSeriesFix({ mode: "set", name: "" })).toHaveProperty("error");
    expect(parseSeriesFix({ mode: "set", name: "X", position: "abc" })).toHaveProperty("error");
  });
});

describe("titleSeries", () => {
  const by = (e: BookcaseEntry, author: string): BookcaseEntry => ({ ...e, book: { ...e.book, authors: [author] } });
  const sequels = () => [
    by(entry("The Dark Forest (The Three-Body Problem Series, #2)", { id: "two", status: "finished" }), "Cixin Liu"),
    by(entry("Death's End (The Three-Body Problem Series, #3)", { id: "three", status: "finished" }), "Cixin Liu"),
    by(entry("The Redemption of Time", { id: "four", status: "finished", series_name: "Three-Body Problem", series_position: 4 }), "Baoshu"),
  ];

  it("a book named after a series on the shelf is its first book", () => {
    const first = by(entry("The Three-Body Problem", { id: "one", status: "finished" }), "Cixin Liu");
    const library = withTitleSeries([first, ...sequels()]);
    expect(seriesOf(library[0])).toMatchObject({ key: "threebodyproblem", position: 1 });
    const { series, standalone } = seriesShelves(library);
    expect(standalone).toEqual([]);
    expect(series).toHaveLength(1);
    expect(series[0].entries.map((e) => e.id)).toEqual(["one", "two", "three", "four"]);
    expect(series[0].summary).toBe("4 of 4 read · Series finished");
  });

  it("also when the catalog files it under another name, alone", () => {
    const first = by(
      entry("The Three-Body Problem", { id: "one", catalog: { name: "Remembrance of Earth's Past", position: 1, count: 3 } }),
      "Cixin Liu",
    );
    expect(titleSeries([first, ...sequels()]).get("one")).toEqual({ name: "Three-Body Problem", position: 1 });
    // With another of the reader's books in that series, the catalog's series stands.
    const second = by(entry("The Dark Forest", { id: "df", catalog: { name: "Remembrance of Earth's Past", position: 2 } }), "Cixin Liu");
    expect(titleSeries([first, second, ...sequels()]).has("one")).toBe(false);
  });

  it("two names for one series are one series", () => {
    // Books 1 and 4 under the series' own name, 2 and 3 under the first book's.
    const past = "Remembrance of Earth's Past";
    const filed = (id: string, title: string, author: string, name: string, position?: number, count?: number, own?: string) =>
      by(entry(title, { id, status: "finished", catalog: { name, position, count }, ...(own == null ? {} : { series_name: own }) }), author);
    const one = filed("one", "The Three-Body Problem", "Liu Cixin", past, 1);
    const two = filed("two", "The Dark Forest", "Liu Cixin", "The Three-Body Problem", 2);
    const three = filed("three", "Death's End", "Cixin Liu", "The Three-Body Problem", 3);
    const four = filed("four", "The Redemption of Time", "Baoshu", past, 4, 5);
    const { series } = seriesShelves(withTitleSeries([four, three, two, one]), { remembranceofearthspast: [{ id: "five", title: "Five", cover_url: null, position: 5 }] });
    expect(series).toHaveLength(1);
    expect(series[0]).toMatchObject({ key: "threebodyproblem", name: "The Three-Body Problem", summary: "4 of 5 read · Next up: #5 Five" });
    expect(series[0].keys.sort()).toEqual(["remembranceofearthspast", "threebodyproblem"]);
    expect(series[0].entries.map((e) => e.id)).toEqual(["one", "two", "three", "four"]);
    // Not when the book isn't the first there, a book has no number, or the reader put a copy there.
    expect(titleSeries([{ ...one, book: { ...one.book, series_position: 5 } }, two, three, four]).size).toBe(0);
    expect(titleSeries([one, two, three, filed("four", "The Redemption of Time", "Baoshu", past)]).size).toBe(0);
    expect(titleSeries([one, two, three, filed("four", "The Redemption of Time", "Baoshu", past, 4, undefined, past)]).size).toBe(0);
  });

  it("leaves alone what the reader fixed, another author's book and a series with no other book", () => {
    const fixed = by(entry("The Three-Body Problem", { id: "one", series_name: "" }), "Cixin Liu");
    expect(titleSeries([fixed, ...sequels()]).size).toBe(0);
    const other = by(entry("The Three-Body Problem", { id: "one" }), "Someone Else");
    expect(titleSeries([other, ...sequels()]).size).toBe(0);
    const alone = by(entry("The Three-Body Problem", { id: "one" }), "Cixin Liu");
    expect(titleSeries([alone]).size).toBe(0);
  });

  it("goes unnumbered when the series already has a book 1", () => {
    const one = by(entry("Dune: The Graphic Novel (Dune, #1)", { id: "p" }), "Frank Herbert");
    const dune = by(entry("Dune", { id: "d" }), "Frank Herbert");
    expect(titleSeries([one, dune]).get("d")).toEqual({ name: "Dune", position: null });
  });
});

describe("seriesEdit", () => {
  const typed = (name: string, position = "") => ({ name, position });
  const catalog = { name: "Dune", position: 2, count: 6 };

  it("writes nothing when the series wasn't touched, guessed or not", () => {
    expect(seriesEdit(entry("Mistborn #2"), typed("Mistborn", "2"))).toBeNull();
    expect(seriesEdit(entry("Dune Messiah", { catalog }), typed(" Dune ", "#2"))).toBeNull();
    expect(seriesEdit(entry("A Standalone"), typed(""))).toBeNull();
    expect(seriesEdit(entry("Dune Messiah", { catalog, series_name: "" }), typed(""))).toBeNull();
  });

  it("goes back to following the book when its own series is typed in", () => {
    const fixed = entry("Dune Messiah", { catalog, series_name: "Cosmere", series_position: 4 });
    expect(seriesEdit(fixed, typed("Dune", "2"))).toEqual({ series_name: null, series_position: null });
    // A book with no series of its own: clearing the fix is the same as following the book.
    expect(seriesEdit(entry("A Standalone", { series_name: "Cosmere" }), typed(""))).toEqual({ series_name: null, series_position: null });
  });

  it("clears a wrong series and sets a new one", () => {
    expect(seriesEdit(entry("Dune Messiah", { catalog }), typed(""))).toEqual({ series_name: "", series_position: null });
    expect(seriesEdit(entry("Dune Messiah", { catalog }), typed("Dune  Chronicles", "2.5"))).toEqual({ series_name: "Dune Chronicles", series_position: 2.5 });
    expect(seriesEdit(entry("Dune Messiah", { catalog }), typed("", "3"))).toHaveProperty("error");
    expect(seriesEdit(entry("Dune Messiah", { catalog }), typed("Dune", "two"))).toHaveProperty("error");
  });
});

describe("seriesGenres", () => {
  const genres: Record<string, string | null> = { a: "fantasy", b: "horror", c: "horror", d: "thriller", e: "fantasy", f: null };
  const book = (id: string, series?: string) => entry(id, { id, catalog: series ? { name: series } : undefined });
  const of = (...books: BookcaseEntry[]) => Object.fromEntries(seriesGenres(books, (e) => genres[e.id]));

  it("gives a series the genre most of its books have", () => {
    expect(of(book("a", "The Dark Tower"), book("b", "The Dark Tower"), book("c", "Dark Tower Series"))).toEqual({ darktower: "horror" });
  });

  it("breaks a tie by name, whatever order the books are in", () => {
    expect(of(book("d", "Pair"), book("a", "Pair"))).toEqual({ pair: "fantasy" });
    expect(of(book("a", "Pair"), book("d", "Pair"))).toEqual({ pair: "fantasy" });
  });

  it("leaves out books with no series and series with no known genre", () => {
    expect(of(book("e"), book("f", "Unknown"))).toEqual({});
  });
});

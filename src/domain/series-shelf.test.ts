import { describe, expect, it } from "vitest";
import { bookcaseSections, sortEntries, type BookcaseEntry } from "./bookcase";
import { parseSeriesFix, seriesOf, seriesShelves } from "./series-shelf";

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

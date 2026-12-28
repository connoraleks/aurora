import { describe, expect, it } from "vitest";
import {
  ALL_SERIES_KEY,
  ARRANGEMENTS,
  arrangedSections,
  arrangementFromSort,
  arrangementSummary,
  DEFAULT_ARRANGEMENT,
  normalizeArrangement,
  orderOffer,
  ordersFor,
  parseArrangement,
  serializeArrangement,
  NO_GENRE_KEY,
  SINGLE_AUTHORS_KEY,
  UNSHELVED_KEY,
  type LibraryArrangement,
} from "./arrangement";
import { libraryLayout, seriesStackId, type BookcaseEntry } from "./bookcase";

type Entry = BookcaseEntry & { id: string };

const book = (
  id: string,
  over: Partial<Pick<Entry, "status" | "rating" | "finished_on" | "updated_at" | "library_position" | "read_position" | "stack_id">> & {
    author?: string;
    series?: [string, number];
    /** The reader's own genre for the copy. */
    genre?: string;
    /** The catalog's genres for the book. */
    subjects?: string[];
    comic?: boolean;
  } = {},
): Entry => ({
  id,
  status: over.status ?? "finished",
  rating: over.rating ?? null,
  finished_on: over.finished_on ?? null,
  updated_at: over.updated_at ?? "2026-01-01T00:00:00Z",
  library_position: over.library_position ?? 0,
  read_position: over.read_position ?? 0,
  stack_id: over.stack_id ?? null,
  genre: over.genre ?? null,
  book: {
    title: id,
    authors: over.author ? [over.author] : [],
    series_name: over.series?.[0] ?? null,
    series_position: over.series?.[1] ?? null,
    subjects: over.subjects ?? [],
    comic_kind: over.comic ? "graphic_novel" : null,
  },
});

const by = (by: LibraryArrangement["by"], order: LibraryArrangement["order"] = "recent", stackSeries = false): LibraryArrangement => ({
  by,
  order,
  stackSeries,
});
const shape = (sections: { key: string; entries: { id: string }[] }[]) => sections.map((s) => `${s.key}: ${s.entries.map((e) => e.id).join(" ")}`);
const tiles = (items: ReturnType<typeof libraryLayout<Entry>>[string]["items"]) =>
  items.map((i) => (i.kind === "book" ? i.entry.id : `[${i.name}: ${i.entries.map((x) => x.id).join(" ")}]`));

describe("the arrangement setting", () => {
  it("lists Status, the default, first", () => {
    expect(ARRANGEMENTS[0]).toBe(DEFAULT_ARRANGEMENT.by);
    expect([...ARRANGEMENTS]).toEqual(["status", "year", "series", "author", "genre", "shelves"]);
  });

  it("round-trips through the cookie", () => {
    for (const a of [DEFAULT_ARRANGEMENT, by("series", "recent", true), by("shelves", "mine"), by("author", "rating", true)]) {
      expect(parseArrangement(serializeArrangement(a))).toEqual(a);
    }
    expect(serializeArrangement(by("series", "recent", true))).toBe("series.recent.1");
  });

  it("falls back to the default for anything unreadable", () => {
    expect(parseArrangement(null)).toEqual(DEFAULT_ARRANGEMENT);
    expect(parseArrangement("")).toEqual(DEFAULT_ARRANGEMENT);
    expect(parseArrangement("colour.title.1")).toEqual(DEFAULT_ARRANGEMENT);
    expect(parseArrangement("genre.title.1")).toEqual(by("genre", "title", true));
    expect(parseArrangement("author")).toEqual(by("author", "recent"));
  });

  it("offers your own order only where it exists", () => {
    expect(ordersFor("year")).toContain("mine");
    expect(ordersFor("shelves")).toContain("mine");
    expect(ordersFor("author")).not.toContain("mine");
    expect(ordersFor("status")).toContain("mine");
    expect(ordersFor("genre")).not.toContain("mine");
    expect(ordersFor("series")).toEqual([]);
    expect(normalizeArrangement(by("author", "mine"))).toEqual(by("author", "recent"));
    expect(normalizeArrangement(by("series", "mine", true))).toEqual(by("series", "mine", true));
  });

  it("turns each old sort into the arrangement that shows the same thing", () => {
    expect(arrangementFromSort("custom")).toEqual(by("year", "mine"));
    expect(arrangementFromSort("recent")).toEqual(by("year", "recent"));
    expect(arrangementFromSort("finished")).toEqual(by("year", "recent"));
    expect(arrangementFromSort("title")).toEqual(by("status", "title"));
    expect(arrangementFromSort("rating")).toEqual(by("status", "rating"));
    expect(arrangementFromSort("author")).toEqual(by("author", "recent"));
    expect(arrangementFromSort("series")).toEqual(by("series", "recent"));
  });

  it("names itself for the menu's button", () => {
    expect(arrangementSummary(by("year"))).toBe("Year read");
    expect(arrangementSummary(by("shelves", "mine", true))).toBe("My shelves · series stacked");
  });
});

describe("arrangedSections", () => {
  const library = [
    book("now", { status: "reading" }),
    book("b26", { finished_on: "2026-03-01", library_position: 2 }),
    book("a26", { finished_on: "2026-01-01", library_position: 1 }),
    book("z25", { finished_on: "2025-05-01", rating: 4 }),
    book("y25", { finished_on: "2025-02-01", rating: 9 }),
    book("next", { status: "want_to_read" }),
  ];

  it("by year in your own order matches the Library's custom order", () => {
    expect(shape(arrangedSections(library, by("year", "mine")))).toEqual([
      "reading: now",
      "finished-2026: a26 b26",
      "finished-2025: z25 y25",
      "want_to_read: next",
    ]);
  });

  it("by year in another order keeps the years and reorders inside", () => {
    expect(shape(arrangedSections(library, by("year", "recent")))[1]).toBe("finished-2026: b26 a26");
    expect(shape(arrangedSections(library, by("year", "rating")))[2]).toBe("finished-2025: y25 z25");
  });

  it("by status keeps Read as one shelf", () => {
    expect(shape(arrangedSections(library, by("status", "title")))).toEqual([
      "reading: now",
      "finished: a26 b26 y25 z25",
      "want_to_read: next",
    ]);
    // Recently updated leads with the latest finish.
    expect(shape(arrangedSections(library, by("status", "recent")))[1]).toBe("finished: b26 a26 z25 y25");
  });

  it("starts by status, Read by date read until you move a book", () => {
    expect(DEFAULT_ARRANGEMENT).toEqual(by("status", "mine"));
    // Your places within a year (library_position) don't shuffle the one Read shelf.
    expect(shape(arrangedSections(library, DEFAULT_ARRANGEMENT))).toEqual([
      "reading: now",
      "finished: b26 a26 z25 y25",
      "want_to_read: next",
    ]);
    // Moved books keep their place (read_position); one finished since lands on top.
    const moved = [
      book("b26", { finished_on: "2026-03-01", read_position: 2 }),
      book("a26", { finished_on: "2026-01-01", read_position: 3 }),
      book("y25", { finished_on: "2025-02-01", read_position: 1 }),
      book("new", { finished_on: "2026-12-01" }),
      book("undated", { finished_on: null }),
    ];
    expect(shape(arrangedSections(moved, DEFAULT_ARRANGEMENT))).toEqual(["finished: new undated y25 b26 a26"]);
    // The other shelves keep your own order within them.
    const reading = [book("r1", { status: "reading", library_position: 2 }), book("r2", { status: "reading", library_position: 1 })];
    expect(shape(arrangedSections(reading, DEFAULT_ARRANGEMENT))).toEqual(["reading: r2 r1"]);
  });

  const series = [
    book("dune2", { series: ["Dune", 2], finished_on: "2026-01-01" }),
    book("solo"),
    book("dune1", { series: ["Dune", 1], finished_on: "2024-01-01" }),
    book("dune3", { series: ["Dune", 3], status: "reading" }),
    book("dune4", { series: ["Dune", 4], status: "want_to_read" }),
    book("earthsea1", { series: ["Earthsea", 1], status: "want_to_read" }),
    book("dropped", { status: "did_not_finish" }),
  ];

  it("by series gives each series you've read from a shelf in reading order", () => {
    const sections = arrangedSections(series, by("series"));
    // Want to read stays its own shelf: Earthsea (nothing read yet) has no shelf of its own.
    expect(shape(sections)).toEqual([
      "reading: dune3",
      "series-dune: dune1 dune2",
      "standalone: solo",
      "want_to_read: dune4 earthsea1",
      "did_not_finish: dropped",
    ]);
    expect(sections.map((s) => s.title)).toEqual(["Reading now", "Dune", "Not in a series", "Want to read", "Didn't finish"]);
    // The series line still counts every book of the series you have.
    expect(sections[1].series?.summary).toBe("2 of 4 read · Reading dune3");
  });

  it("by series with Stack series is one shelf of stacks", () => {
    const sections = arrangedSections(series, by("series", "recent", true));
    expect(sections.map((s) => [s.key, s.title, s.count])).toEqual([
      ["reading", "Reading now", undefined],
      [ALL_SERIES_KEY, "Series", "1 series"],
      ["standalone", "Not in a series", undefined],
      ["want_to_read", "Want to read", undefined],
      ["did_not_finish", "Didn't finish", undefined],
    ]);
    const more = [...series, book("earthsea2", { series: ["Earthsea", 2], status: "want_to_read" }), book("earthsea0", { series: ["Earthsea", 0.5] })];
    const stacked = arrangedSections(more, by("series", "recent", true));
    const layout = libraryLayout(stacked, {}, { stackSeries: true });
    // A series with one book on a shelf stays a book; Want to read stacks its own.
    expect(tiles(layout[ALL_SERIES_KEY].items)).toEqual(["[Dune: dune1 dune2]", "earthsea0"]);
    expect(tiles(layout.want_to_read.items)).toEqual(["dune4", "[Earthsea: earthsea1 earthsea2]"]);
    expect(tiles(layout.reading.items)).toEqual(["dune3"]);
  });

  it("by author shelves anyone with two or more books, most books first", () => {
    const authors = [
      book("a1", { author: "Ann Leckie" }),
      book("c1", { author: "Susanna Clarke" }),
      book("l1", { author: "Ursula K. Le Guin" }),
      book("l2", { author: "Ursula K. Le Guin" }),
      book("l3", { author: "ursula k. le guin" }),
      book("a2", { author: "Ann Leckie" }),
      book("anon"),
    ];
    const sections = arrangedSections(authors, by("author", "title"));
    expect(sections.map((s) => s.title)).toEqual(["Ursula K. Le Guin", "Ann Leckie", "One book each"]);
    expect(shape(sections)).toEqual(["author-ursula-k-le-guin: l1 l2 l3", "author-ann-leckie: a1 a2", `${SINGLE_AUTHORS_KEY}: anon c1`]);
    expect(arrangedSections([book("x", { author: "A" }), book("y", { author: "B" })], by("author")).map((s) => s.title)).toEqual(["Authors"]);
    // Authors are shelves of what you've read: a book you only want to read doesn't count toward one.
    const wanted = [...authors, book("c2", { author: "Susanna Clarke", status: "want_to_read" }), book("l4", { author: "Ursula K. Le Guin", status: "reading" })];
    expect(shape(arrangedSections(wanted, by("author", "title")))).toEqual([
      "reading: l4",
      "author-ursula-k-le-guin: l1 l2 l3",
      "author-ann-leckie: a1 a2",
      `${SINGLE_AUTHORS_KEY}: anon c1`,
      "want_to_read: c2",
    ]);
  });

  it("by genre shelves what you've read under one genre each, most books first", () => {
    const books = [
      book("f1", { subjects: ["fantasy", "adventure"] }),
      book("f2", { subjects: ["fantasy"] }),
      book("s1", { subjects: ["science-fiction", "fantasy"] }),
      // Your own pick for a copy wins over the catalog's.
      book("mine", { subjects: ["fantasy"], genre: "horror" }),
      // A pick that isn't a genre we know is ignored; so is a subject we don't know.
      book("odd", { subjects: ["steampunk", "mystery"], genre: "vibes" }),
      // A comic with no genre of its own is a graphic novel.
      book("comic", { comic: true }),
      book("none"),
      book("soon", { subjects: ["fantasy"], status: "want_to_read" }),
      book("now", { subjects: ["romance"], status: "reading" }),
    ];
    const sections = arrangedSections(books, by("genre", "title"));
    expect(shape(sections)).toEqual([
      "reading: now",
      "genre-fantasy: f1 f2",
      // One book each: in the genre list's own order.
      "genre-science-fiction: s1",
      "genre-mystery: odd",
      "genre-horror: mine",
      "genre-graphic-novels: comic",
      `${NO_GENRE_KEY}: none`,
      "want_to_read: soon",
    ]);
    expect(sections.map((s) => s.title).slice(1, 3)).toEqual(["Fantasy", "Science fiction"]);
    expect(sections.find((s) => s.key === NO_GENRE_KEY)?.title).toBe("No genre yet");
    expect(arrangedSections([book("a"), book("b")], by("genre")).map((s) => s.title)).toEqual(["No genres found yet"]);
  });

  it("by your shelves keeps your order, shows a book on each of its shelves, then the rest", () => {
    const shelves = [
      { id: "s1", name: "Cozy", entryIds: ["z25", "now", "gone"] },
      { id: "s2", name: "Empty", entryIds: [] },
      { id: "s3", name: "Favorites", entryIds: ["y25", "z25"] },
    ];
    // A shelf holds what you put on it, whatever its status; the status shelves get the rest.
    expect(shape(arrangedSections(library, by("shelves", "mine"), { shelves }))).toEqual([
      "shelf-s1: z25 now",
      "shelf-s3: y25 z25",
      `${UNSHELVED_KEY}: b26 a26`,
      "want_to_read: next",
    ]);
    expect(shape(arrangedSections(library, by("shelves", "title"), { shelves }))[0]).toBe("shelf-s1: now z25");
    expect(arrangedSections(library, by("shelves", "mine")).map((s) => s.title)).toEqual(["Reading now", "No shelves yet", "Want to read"]);
  });
});

describe("Stack series", () => {
  const dune = (id: string, n: number, over: Parameters<typeof book>[1] = {}) => book(id, { series: ["Dune", n], ...over });

  it("stacks a series read over several years in the year of the latest finish", () => {
    const entries = [
      dune("three", 3, { finished_on: "2026-02-01" }),
      book("solo", { finished_on: "2026-01-05" }),
      dune("two", 2, { finished_on: "2025-06-01" }),
      dune("one", 1, { finished_on: "2024-09-01" }),
    ];
    const sections = arrangedSections(entries, by("year", "recent", true));
    const layout = libraryLayout(sections, {}, { stackSeries: true });
    expect(tiles(layout["finished-2026"].items)).toEqual(["[Dune: one two three]", "solo"]);
    expect(layout["finished-2025"].elsewhere).toEqual([
      { id: seriesStackId("dune"), name: "Dune", count: 1, home: "finished-2026", series: "dune" },
    ]);
    expect(tiles(layout["finished-2024"].items)).toEqual([]);
  });

  it("is off unless asked for", () => {
    const sections = arrangedSections([dune("one", 1), dune("two", 2)], by("status", "title"));
    expect(tiles(libraryLayout(sections, {}).finished.items)).toEqual(["one", "two"]);
  });

  it("stacks each shelf's own books, and never Reading now or a one-series shelf", () => {
    const entries = [
      dune("one", 1),
      dune("two", 2),
      dune("three", 3, { status: "want_to_read" }),
      dune("four", 4, { status: "want_to_read" }),
      dune("r1", 5, { status: "reading" }),
      dune("r2", 6, { status: "reading" }),
    ];
    const layout = libraryLayout(arrangedSections(entries, by("status", "title", true)), {}, { stackSeries: true });
    expect(tiles(layout.reading.items)).toEqual(["r1", "r2"]);
    expect(tiles(layout.finished.items)).toEqual(["[Dune: one two]"]);
    expect(tiles(layout.want_to_read.items)).toEqual(["[Dune: three four]"]);
    expect(layout.want_to_read.elsewhere).toEqual([]);
    const shelf = libraryLayout([{ key: "series-dune", entries }], {}, { stackSeries: true });
    expect(shelf["series-dune"].items.every((i) => i.kind === "book")).toBe(true);
  });

  it("takes over a stack of your own that is exactly one series, and leaves your other stacks", () => {
    const entries = [
      dune("one", 1, { stack_id: "mine" }),
      dune("two", 2, { stack_id: "mine" }),
      dune("three", 3),
      book("x", { stack_id: "cozy" }),
      book("y", { stack_id: "cozy" }),
    ];
    const layout = libraryLayout([{ key: "finished", entries }], { mine: "My Dune", cozy: "Cozy" }, { stackSeries: true });
    const items = layout.finished.items;
    expect(tiles(items)).toEqual(["[Dune: one two three]", "[Cozy: x y]"]);
    expect(items[0]).toMatchObject({ id: seriesStackId("dune"), series: "dune" });
    expect(items[1]).toMatchObject({ id: "cozy" });
    expect((items[1] as { series?: string }).series).toBeUndefined();
  });

  it("keeps a stack of your own that mixes a series with other books", () => {
    const entries = [dune("one", 1, { stack_id: "mix" }), book("x", { stack_id: "mix" }), dune("two", 2), dune("three", 3)];
    const layout = libraryLayout([{ key: "finished", entries }], { mix: "Mixed" }, { stackSeries: true });
    expect(tiles(layout.finished.items)).toEqual(["[Mixed: one x]", "[Dune: two three]"]);
  });
});

// The same cases as testOrderOffer in ArrangementTests.swift.
describe("orderOffer", () => {
  it("has nothing to say in My order", () => {
    for (const group of ["status", "year", "shelves"] as const) expect(orderOffer(by(group, "mine"))).toBeNull();
  });

  it("keeps the shelves and stacks, and only changes the sort", () => {
    expect(orderOffer(by("year", "title", true))).toEqual({
      why: "Sorted by title",
      button: "Use My order",
      arrangement: by("year", "mine", true),
      places: true,
    });
    expect(orderOffer(by("status", "recent"))?.why).toBe("Recently updated first");
    expect(orderOffer(by("shelves", "rating"))?.why).toBe("Sorted by rating");
  });

  it("goes back to Status from groups that have no order of yours", () => {
    for (const group of ["author", "genre", "series"] as const)
      expect(orderOffer(by(group, "recent"))).toEqual({ why: `Grouped by ${group}`, button: "Group by Status", arrangement: by("status", "mine"), places: false });
  });
});

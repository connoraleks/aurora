import { describe, expect, it } from "vitest";
import { bookcaseHref, parseCollapsed, profileFoldPrefix, profileFolds, serializeCollapsed, toggleCollapsed, sectionsFold, MAX_COLLAPSED, byRecentActivity, bookcaseSections, countLabel, dropIntent, filterEntries, filterKind, offersKindFilter, parseKind, finishedByYear, parseSort, sectionDrop, elsewhereLabel, libraryLayout, sharedSeries, stackGroupKey, stackName, stackOrder, stackFan, stackFanTransform, stackYears, sectionTakesDrops, sortEntries, validateShelfName, type BookcaseEntry } from "./bookcase";

const entry = (id: string, over: Partial<BookcaseEntry> & { title?: string; author?: string } = {}): BookcaseEntry => ({
  id,
  status: over.status ?? "finished",
  rating: over.rating ?? null,
  finished_on: over.finished_on ?? null,
  updated_at: over.updated_at ?? "2026-01-01T00:00:00Z",
  book: { title: over.title ?? id, authors: over.author ? [over.author] : [] },
});

describe("sortEntries", () => {
  it("sorts by title ignoring leading articles", () => {
    const list = [entry("a", { title: "The Wind" }), entry("b", { title: "Piranesi" }), entry("c", { title: "A Memory" })];
    expect(sortEntries(list, "title").map((e) => e.id)).toEqual(["c", "b", "a"]);
  });

  it("sorts by author's last name", () => {
    const list = [entry("a", { author: "Susanna Clarke" }), entry("b", { author: "Ursula K. Le Guin" }), entry("c", { author: "Ann Leckie" })];
    expect(sortEntries(list, "author").map((e) => e.id)).toEqual(["a", "b", "c"]);
  });

  it("puts the best rated first and unrated last", () => {
    const list = [entry("a", { rating: 6 }), entry("b"), entry("c", { rating: 10 })];
    expect(sortEntries(list, "rating").map((e) => e.id)).toEqual(["c", "a", "b"]);
  });

  it("sorts by finish date with undated books last", () => {
    const list = [entry("a", { finished_on: "2025-03-01" }), entry("b"), entry("c", { finished_on: "2026-02-01" })];
    expect(sortEntries(list, "finished").map((e) => e.id)).toEqual(["c", "a", "b"]);
  });

  it("falls back to recent for unknown sorts", () => {
    expect(parseSort("nonsense")).toBe("recent");
    expect(parseSort("rating")).toBe("rating");
  });
});

describe("finishedByYear", () => {
  it("groups finished books by year, newest first, undated last", () => {
    const groups = finishedByYear([
      entry("a", { finished_on: "2025-05-01" }),
      entry("b"),
      entry("c", { finished_on: "2026-01-09" }),
      entry("d", { finished_on: "2026-07-09" }),
      entry("e", { status: "reading" }),
    ]);
    expect(groups.map((g) => [g.year, g.entries.map((e) => e.id)])).toEqual([
      [2026, ["d", "c"]],
      [2025, ["a"]],
      [null, ["b"]],
    ]);
  });
});

describe("validateShelfName", () => {
  it("trims and rejects duplicates and blanks", () => {
    expect(validateShelfName("  Cozy   fantasy ", [])).toEqual({ name: "Cozy fantasy" });
    expect(validateShelfName("favorites", ["Favorites"])).toHaveProperty("error");
    expect(validateShelfName("   ", [])).toHaveProperty("error");
    expect(validateShelfName("x".repeat(61), [])).toHaveProperty("error");
  });
});

describe("bookcaseSections", () => {
  const e = (id: string, status: BookcaseEntry["status"], finished_on: string | null = null): BookcaseEntry => ({
    id,
    status,
    rating: null,
    finished_on,
    updated_at: `2026-01-0${id.length}T00:00:00Z`,
    book: { title: id, authors: [] },
  });
  const shelf = [e("a", "reading"), e("b", "finished", "2025-03-01"), e("c", "finished", "2026-02-01"), e("d", "want_to_read"), e("ee", "finished")];

  it("groups finished books by year when sorting by date", () => {
    expect(bookcaseSections(shelf, "recent").map((s) => s.title)).toEqual([
      "Reading now",
      "Read in 2026",
      "Read in 2025",
      "Read, date unknown",
      "Want to read",
    ]);
  });

  it("keeps one Read section for other sorts", () => {
    const sections = bookcaseSections(shelf, "title");
    expect(sections.map((s) => s.title)).toEqual(["Reading now", "Read", "Want to read"]);
    expect(sections[1].entries.map((x) => x.id)).toEqual(["b", "c", "ee"]);
  });
});

describe("bookcaseHref", () => {
  it("leaves defaults out", () => {
    expect(bookcaseHref("/shelf", { view: "covers", sort: "recent" })).toBe("/shelf");
    expect(bookcaseHref("/shelf", { view: "list", sort: "title", shelf: "x" })).toBe("/shelf?shelf=x&sort=title&view=list");
  });
});

describe("filterEntries", () => {
  const list = [
    entry("a", { title: "Jane Eyre", author: "Charlotte Brontë", status: "finished" }),
    entry("b", { title: "The Way of Kings", author: "Brandon Sanderson", status: "reading" }),
    entry("c", { title: "Words of Radiance", author: "Brandon Sanderson", status: "want_to_read" }),
  ];

  it("matches every word against title and author, ignoring case and accents", () => {
    expect(filterEntries(list, { query: "bronte" }).map((e) => e.id)).toEqual(["a"]);
    expect(filterEntries(list, { query: "sanderson KINGS" }).map((e) => e.id)).toEqual(["b"]);
    expect(filterEntries(list, { query: "  " })).toHaveLength(3);
  });

  it("matches the series, the reader's own fix first", () => {
    const withSeries = [{ ...list[1], series_name: "Stormlight" }, { ...list[2], book: { ...list[2].book, series_name: "The Stormlight Archive" } }];
    expect(filterEntries(withSeries, { query: "stormlight" })).toHaveLength(2);
  });

  it("narrows to one status, with or without words", () => {
    expect(filterEntries(list, { status: "reading" }).map((e) => e.id)).toEqual(["b"]);
    expect(filterEntries(list, { query: "sanderson", status: "want_to_read" }).map((e) => e.id)).toEqual(["c"]);
  });

  it("keeps the search and status in bookcase links", () => {
    expect(bookcaseHref("/shelf", { query: " kings ", status: "reading", sort: "title" })).toBe("/shelf?q=kings&status=reading&sort=title");
  });
});

describe("custom order", () => {
  const e = (id: string, title: string, updated: string): BookcaseEntry => ({
    id,
    status: "want_to_read",
    rating: null,
    finished_on: null,
    updated_at: updated,
    book: { title, authors: [] },
  });

  it("keeps a custom shelf in the reader's order", () => {
    const list = [e("b", "Zed", "2026-01-01"), e("a", "Alpha", "2026-02-01")];
    expect(sortEntries(list, "custom").map((x) => x.id)).toEqual(["b", "a"]);
  });

  it("is the default on your own Library and custom shelves, not a friend's bookcase", () => {
    expect(parseSort(undefined, true)).toBe("custom");
    expect(parseSort(undefined, false)).toBe("recent");
    expect(parseSort("custom", false)).toBe("recent");
    expect(bookcaseHref("/shelf", { shelf: "s1", sort: "custom" })).toBe("/shelf?shelf=s1");
    expect(bookcaseHref("/shelf", { shelf: "s1", sort: "recent" })).toBe("/shelf?shelf=s1&sort=recent");
    expect(bookcaseHref("/shelf", { sort: "custom" })).toBe("/shelf");
    expect(bookcaseHref("/shelf", { own: true, sort: "custom" })).toBe("/shelf");
    expect(bookcaseHref("/shelf", { own: true, sort: "recent" })).toBe("/shelf?sort=recent");
  });

  it("reads as recently updated until you arrange a section", () => {
    const list = [e("b", "Zed", "2026-01-01"), e("a", "Alpha", "2026-02-01")];
    expect(bookcaseSections(list, "custom")[0].entries.map((x) => x.id)).toEqual(["a", "b"]);
  });

  it("puts arranged books in your order, new ones first", () => {
    const reading = (id: string, updated: string, library_position: number): BookcaseEntry => ({
      ...e(id, id, updated),
      status: "reading",
      library_position,
    });
    const list = [reading("new", "2026-03-01", 0), reading("x", "2026-02-01", 2), reading("y", "2026-01-01", 1)];
    expect(bookcaseSections(list, "custom")[0].entries.map((x) => x.id)).toEqual(["new", "y", "x"]);
    // Other sorts ignore it.
    expect(bookcaseSections(list, "recent")[0].entries.map((x) => x.id)).toEqual(["new", "x", "y"]);
  });

  it("keeps finished years by date until arranged", () => {
    const read = (id: string, finished_on: string, library_position = 0): BookcaseEntry => ({
      ...e(id, id, "2026-01-01"),
      status: "finished",
      finished_on,
      library_position,
    });
    const list = [read("old", "2026-01-05"), read("late", "2026-06-01"), read("pinned", "2026-02-01", 1)];
    expect(bookcaseSections(list, "custom")[0].entries.map((x) => x.id)).toEqual(["late", "old", "pinned"]);
  });
});

describe("byRecentActivity", () => {
  const r = (id: string, updated_at: string, last_active_at: string | null = null) => ({ id, updated_at, last_active_at });

  it("leads with the book you were last in", () => {
    const list = [r("logged", "2026-12-10T10:00:00Z", "2026-12-10T10:00:00Z"), r("opened", "2026-12-01T10:00:00Z", "2026-12-12T08:00:00Z")];
    expect(byRecentActivity(list).map((x) => x.id)).toEqual(["opened", "logged"]);
  });

  it("puts books you were never in after, newest update first", () => {
    const list = [r("imported", "2026-12-12T00:00:00Z"), r("older", "2026-11-01T00:00:00Z"), r("active", "2026-01-01T00:00:00Z", "2026-02-01T00:00:00Z")];
    expect(byRecentActivity(list).map((x) => x.id)).toEqual(["active", "imported", "older"]);
  });
});

describe("sectionDrop", () => {
  const today = "2026-12-13";
  const read = (finished_on: string | null) => ({ status: "finished" as const, finished_on });

  it("moves between statuses", () => {
    expect(sectionDrop("want_to_read", { status: "reading", finished_on: null }, today)).toEqual({ kind: "status", status: "want_to_read" });
    expect(sectionDrop("reading", { status: "reading", finished_on: null }, today)).toBeNull();
    expect(sectionDrop("did_not_finish", read("2026-03-01"), today)).toEqual({ kind: "status", status: "did_not_finish" });
  });

  it("drops a dated read into date unknown", () => {
    expect(sectionDrop("finished-undated", read("2026-03-01"), today)).toEqual({ kind: "undated" });
    expect(sectionDrop("finished-undated", { status: "reading", finished_on: null }, today)).toEqual({ kind: "undated" });
    expect(sectionDrop("finished-undated", read(null), today)).toBeNull();
  });

  it("asks for a day in the year it was dropped on", () => {
    expect(sectionDrop("finished-2026", read("2026-03-01"), today)).toBeNull();
    expect(sectionDrop("finished-2024", read("2026-03-01"), today)).toEqual({ kind: "pick_date", suggested: "2024-03-01" });
    expect(sectionDrop("finished-2025", read("2024-02-29"), today)).toEqual({ kind: "pick_date", suggested: "2025-02-28" });
    expect(sectionDrop("finished-2023", read(null), today)).toEqual({ kind: "pick_date", suggested: "2023-12-31" });
    expect(sectionDrop("finished-2026", read(null), today)).toEqual({ kind: "pick_date", suggested: today });
    // Never a day in the future.
    expect(sectionDrop("finished-2026", read("2025-12-25"), today)).toEqual({ kind: "pick_date", suggested: today });
    expect(sectionDrop("finished-2026", read("2025-06-01"), today)).toEqual({ kind: "pick_date", suggested: "2026-06-01" });
    expect(sectionDrop("finished", { status: "reading", finished_on: null }, today)).toEqual({ kind: "pick_date", suggested: today });
  });

  it("leaves series shelves alone", () => {
    expect(sectionTakesDrops("series-dune")).toBe(false);
    expect(sectionTakesDrops("standalone")).toBe(false);
    expect(sectionTakesDrops("finished-2024")).toBe(true);
    expect(sectionDrop("series-dune", read(null), today)).toBeNull();
  });
});

describe("stacks", () => {
  const e = (id: string, stack_id: string | null = null, authors = ["A. Writer"], series_name: string | null = null): BookcaseEntry & { id: string } => ({
    id,
    status: "want_to_read",
    rating: null,
    finished_on: null,
    updated_at: "2026-01-01",
    stack_id,
    book: { title: id, authors, series_name },
  });

  const show = (items: ReturnType<typeof libraryLayout<BookcaseEntry & { id: string }>>[string]["items"]) =>
    items.map((i) => (i.kind === "book" ? i.entry.id : `${i.name}:${i.entries.map((x) => x.id).join("")}`));
  /** A Read book: finished on a day, optionally stacked, in a series at a position, placed in its stack. */
  const read = (id: string, finished_on: string | null, stack_id: string | null = null, position: number | null = null, stack_position = 0) => ({
    ...e(id, stack_id, ["A. Writer"], position == null ? null : "Dune"),
    status: "finished" as const,
    finished_on,
    stack_position,
    book: { title: id, authors: ["A. Writer"], series_name: position == null ? null : "Dune", series_position: position },
  });

  it("folds a stack into one tile where its first book was", () => {
    const layout = libraryLayout([{ key: "want_to_read", entries: [e("a"), e("b", "s"), e("c"), e("d", "s")] }], { s: "Cozy" });
    expect(show(layout.want_to_read.items)).toEqual(["a", "Cozy:bd", "c"]);
    expect(layout.want_to_read.elsewhere).toEqual([]);
  });

  it("shows a lone member, or one of an unknown stack, as a book", () => {
    const one = (entries: (BookcaseEntry & { id: string })[], names: Record<string, string>) =>
      libraryLayout([{ key: "want_to_read", entries }], names).want_to_read.items;
    expect(one([e("a", "s"), e("b")], { s: "Cozy" }).every((i) => i.kind === "book")).toBe(true);
    expect(one([e("a", "x"), e("b", "x")], {}).every((i) => i.kind === "book")).toBe(true);
  });

  it("keeps a series read over several years in one stack, in the year of the latest finish", () => {
    const entries = [read("three", "2026-02-01", "s", 3), read("solo", "2026-01-05"), read("two", "2025-06-01", "s", 2), read("other", "2025-03-01"), read("one", "2024-09-01", "s", 1)];
    const sections = bookcaseSections(entries, "custom");
    expect(sections.map((s) => s.key)).toEqual(["finished-2026", "finished-2025", "finished-2024"]);
    const layout = libraryLayout(sections, { s: "Dune" });
    // The tile holds every book, in reading order, where the 2026 book stood.
    expect(show(layout["finished-2026"].items)).toEqual(["Dune:onetwothree", "solo"]);
    // The older years keep counting their books, and say where they are.
    expect(show(layout["finished-2025"].items)).toEqual(["other"]);
    expect(layout["finished-2025"].elsewhere).toEqual([{ id: "s", name: "Dune", count: 1, home: "finished-2026" }]);
    expect(show(layout["finished-2024"].items)).toEqual([]);
    expect(layout["finished-2024"].elsewhere).toEqual([{ id: "s", name: "Dune", count: 1, home: "finished-2026" }]);
    expect(sections.map((s) => s.entries.length)).toEqual([2, 2, 1]);
  });

  it("leaves series shelves without stacks", () => {
    const sections = [{ key: "series-dune", entries: [read("one", "2024-09-01", "s", 1), read("two", "2025-06-01", "s", 2)] }];
    expect(show(libraryLayout(sections, { s: "Dune" })["series-dune"].items)).toEqual(["one", "two"]);
  });

  it("says where a year's stacked books are", () => {
    const stack = { id: "s", name: "Dune", count: 3, home: "finished-2026" };
    expect(elsewhereLabel(stack, false, "Read in 2026")).toBe("3 more in your “Dune” stack, under Read in 2026");
    expect(elsewhereLabel({ ...stack, count: 1 }, true, "Read in 2026")).toBe("1 book in your “Dune” stack, under Read in 2026");
    expect(elsewhereLabel(stack, true, null, "comics")).toBe("3 comics in your “Dune” stack");
    // On someone's profile it isn't yours.
    expect(elsewhereLabel(stack, false, "Read in 2026", null, false)).toBe("3 more in the “Dune” stack, under Read in 2026");
  });

  it("orders a stack by series, else by when its books were read, until you arrange it", () => {
    const ids = (list: { id: string }[]) => list.map((x) => x.id).join("");
    expect(ids(stackOrder([read("c", "2024-01-01", "s", 3), read("a", "2026-01-01", "s", 1), read("b", null, "s", 2)]))).toBe("abc");
    expect(ids(stackOrder([read("c", "2026-01-01", "s"), read("a", null, "s"), read("b", "2024-01-01", "s")]))).toBe("abc");
    // Your own order wins; a book added since goes last.
    expect(ids(stackOrder([read("a", "2024-01-01", "s", 1), read("b", "2025-01-01", "s", 2, 1), read("c", "2026-01-01", "s", 3, 2)]))).toBe("bca");
    // Other statuses keep their section's order.
    expect(ids(stackOrder([{ ...e("b", "s"), library_position: 2 }, { ...e("a", "s"), library_position: 1 }]))).toBe("ab");
  });

  it("gives the years a stack was read over, only when more than one", () => {
    expect(stackYears([read("a", "2024-05-01"), read("b", "2026-01-01"), read("c", null)])).toBe("2024–26");
    expect(stackYears([read("a", "1999-05-01"), read("b", "2003-01-01")])).toBe("1999–2003");
    expect(stackYears([read("a", "2024-05-01"), read("b", "2024-12-01")])).toBeNull();
    expect(stackYears([e("a"), e("b")])).toBeNull();
  });

  it("stacks books by status, whatever year they were read", () => {
    expect(stackGroupKey(read("a", "2024-05-01"))).toBe(stackGroupKey(read("b", "2026-01-01")));
    expect(stackGroupKey(read("a", "2024-05-01"))).not.toBe(stackGroupKey(e("b")));
  });

  it("names a new stack after a shared series, then a shared author", () => {
    expect(stackName([e("a", null, ["X"], "Dune"), e("b", null, ["Y"], "Dune")])).toBe("Dune");
    expect(stackName([e("a", null, ["Ursula K. Le Guin"]), e("b", null, ["Ursula K. Le Guin"])])).toBe("Ursula K. Le Guin");
    expect(stackName([e("a", null, ["X"]), e("b", null, ["Y"])])).toBe("Stack");
  });
});

describe("dropIntent", () => {
  it("stacks only on the center of a cover", () => {
    expect(dropIntent(0.5, 0.5, false, true)).toBe("stack");
    expect(dropIntent(0.3, 0.5, false, true)).toBe("before");
    expect(dropIntent(0.7, 0.5, false, true)).toBe("after");
    expect(dropIntent(0.55, 0.1, false, true)).toBe("after");
    expect(dropIntent(0.45, 0.9, false, true)).toBe("before");
  });
  it("never stacks where stacking doesn't apply", () => {
    expect(dropIntent(0.5, 0.5, false, false)).toBe("after");
    expect(dropIntent(0.5, 0.5, true, false)).toBe("after");
  });
  it("splits list rows top and bottom", () => {
    expect(dropIntent(0.9, 0.2, true, true)).toBe("before");
    expect(dropIntent(0.1, 0.5, true, true)).toBe("stack");
    expect(dropIntent(0.1, 0.8, true, true)).toBe("after");
  });
});

describe("stack names", () => {
  const book = (title: string, authors: string[], series?: string) =>
    ({ id: title, status: "finished", rating: null, finished_on: null, updated_at: "", book: { title, authors, series_name: series ?? null, series_position: null } }) as unknown as BookcaseEntry;
  it("prefers the series the books share", () => {
    expect(stackName([book("Dungeon Crawler Carl", ["Matt Dinniman"], "Dungeon Crawler Carl"), book("Carl's Doomsday Scenario", ["Matt Dinniman"], "Dungeon Crawler Carl")])).toBe("Dungeon Crawler Carl");
    expect(sharedSeries([book("A", ["X"], "Saga"), book("B", ["X"])])).toBeNull();
  });
  it("falls back to the shared author, then Stack", () => {
    expect(stackName([book("A", ["Matt Dinniman"]), book("B", ["Matt Dinniman"])])).toBe("Matt Dinniman");
    expect(stackName([book("A", ["X"]), book("B", ["Y"])])).toBe("Stack");
  });
});

describe("books or comics", () => {
  const comic = (id: string, kind = "issue"): BookcaseEntry => ({ ...entry(id), book: { title: id, authors: [], comic_kind: kind } });
  const list = [entry("novel"), comic("saga-1"), comic("maus", "graphic_novel"), entry("memoir")];

  it("keeps only books or only comics", () => {
    expect(filterKind(list, "books").map((e) => e.id)).toEqual(["novel", "memoir"]);
    expect(filterKind(list, "comics").map((e) => e.id)).toEqual(["saga-1", "maus"]);
    expect(filterKind(list, null)).toHaveLength(4);
  });

  it("combines with search and status", () => {
    expect(filterEntries(list, { query: "saga", kind: "books" })).toEqual([]);
    expect(filterEntries(list, { query: "saga", kind: "comics" }).map((e) => e.id)).toEqual(["saga-1"]);
  });

  it("offers the switch only when there are both, or one is picked", () => {
    expect(offersKindFilter(list, null)).toBe(true);
    expect(offersKindFilter([entry("a"), entry("b")], null)).toBe(false);
    expect(offersKindFilter([comic("a")], null)).toBe(false);
    expect(offersKindFilter([entry("a")], "comics")).toBe(true);
  });

  it("reads the URL and writes it back", () => {
    expect(parseKind("comics")).toBe("comics");
    expect(parseKind("films")).toBeNull();
    expect(bookcaseHref("/shelf", { kind: "comics", own: true })).toBe("/shelf?type=comics");
    expect(bookcaseHref("/people/ana", { kind: null })).toBe("/people/ana");
  });

  it("counts comics as comics", () => {
    expect(countLabel(1, "comics")).toBe("1 comic");
    expect(countLabel(3, "books")).toBe("3 books");
  });
});

describe("folded sections", () => {
  it("round-trips through the cookie value", () => {
    const keys = ["reading", "finished-2024", "series-dungeon crawler carl"];
    expect(parseCollapsed(serializeCollapsed(keys))).toEqual(keys);
  });

  it("treats a missing or broken cookie as nothing folded", () => {
    expect(parseCollapsed(undefined)).toEqual([]);
    expect(parseCollapsed("")).toEqual([]);
    expect(parseCollapsed("%7Bnot-json")).toEqual([]);
    expect(parseCollapsed(encodeURIComponent('{"a":1}'))).toEqual([]);
    expect(parseCollapsed(encodeURIComponent('["reading", 3, "", "reading"]'))).toEqual(["reading"]);
  });

  it("folds and unfolds one section without touching the others", () => {
    expect(toggleCollapsed(["reading"], "finished-2023", true)).toEqual(["reading", "finished-2023"]);
    expect(toggleCollapsed(["reading", "finished-2023"], "reading", false)).toEqual(["finished-2023"]);
    expect(toggleCollapsed(["reading"], "reading", true)).toEqual(["reading"]);
  });

  it("keeps only the most recently folded sections", () => {
    const many = Array.from({ length: MAX_COLLAPSED }, (_, i) => `finished-${1900 + i}`);
    const next = toggleCollapsed(many, "reading", true);
    expect(next).toHaveLength(MAX_COLLAPSED);
    expect(next[0]).toBe("finished-1901");
    expect(next.at(-1)).toBe("reading");
  });

  it("keeps each profile's folds apart, under the owner's short id", () => {
    const ana = "3F2A9C1B-0000-4000-8000-000000000001";
    const ben = "7d4e1a2b-0000-4000-8000-000000000002";
    expect(profileFoldPrefix(ana)).toBe("3f2a9c1b:");
    const keys = [`${profileFoldPrefix(ana)}want_to_read`, `${profileFoldPrefix(ben)}reading`, "reading", `${profileFoldPrefix(ana)}finished-2024`, profileFoldPrefix(ana)];
    expect(profileFolds(keys, ana)).toEqual(["want_to_read", "finished-2024"]);
    expect(profileFolds(keys, ben)).toEqual(["reading"]);
    expect(profileFolds(parseCollapsed(serializeCollapsed(keys)), ana)).toEqual(["want_to_read", "finished-2024"]);
  });

  it("folds only the whole Library, not a shelf, a stack or a search", () => {
    expect(sectionsFold({ shelf: false, stack: false, searching: false })).toBe(true);
    expect(sectionsFold({ shelf: true, stack: false, searching: false })).toBe(false);
    expect(sectionsFold({ shelf: false, stack: true, searching: false })).toBe(false);
    expect(sectionsFold({ shelf: false, stack: false, searching: true })).toBe(false);
  });
});

describe("stackFan", () => {
  it("stands the front cover on the shelf, untilted", () => {
    expect(stackFan(0)).toEqual({ scale: 0.84, shift: 0, tilt: 0 });
    expect(stackFanTransform(0)).toBe("translateX(84%) rotate(0deg) translateX(-84%) scale(0.84)");
  });

  it("keeps every cover behind it on the shelf and inside the tile", () => {
    // A 2:3 tile, 1 wide: each cover pivots on its bottom-right corner.
    for (const back of [1, 2]) {
      const { scale, shift, tilt } = stackFan(back);
      const t = (tilt * Math.PI) / 180;
      const pivot = shift + scale;
      // Bottom-left corner: lifted off the shelf (y up is negative), not dipping below it.
      expect(-scale * Math.sin(t)).toBeLessThanOrEqual(0);
      expect(pivot - scale * Math.cos(t)).toBeGreaterThanOrEqual(0);
      // Top-right corner: no further right than the tile's edge.
      expect(pivot + 1.5 * scale * Math.sin(t)).toBeLessThanOrEqual(1.005);
      // Smaller than the cover in front of it.
      expect(scale).toBeLessThan(stackFan(back - 1).scale);
    }
  });
});

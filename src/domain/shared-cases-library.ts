import {
  ARRANGE_LABELS,
  arrangedSections,
  ARRANGEMENTS,
  INSIDE_ORDER_LABELS,
  INSIDE_ORDERS,
  normalizeArrangement,
  orderOffer,
  ordersFor,
  parseArrangement,
  serializeArrangement,
  type ArrangeShelf,
  type LibraryArrangement,
} from "./arrangement";
import { libraryPicks } from "./add-to-shelf";
import {
  elsewhereLabel,
  filterEntries,
  KIND_LABELS,
  KINDS,
  dropIntent,
  libraryLayout,
  offersKindFilter,
  parseSort,
  sharedSeries,
  SORT_LABELS,
  SORT_NOTES,
  sortEntries,
  SORTS,
  sectionDrop,
  sectionTakesDrops,
  stackFan,
  stackName,
  stackOrder,
  stackYears,
  toggleCollapsed,
  USE_MY_ORDER,
  validateShelfName,
  type BookcaseEntry,
  type BookcaseKind,
  type BookcaseStatus,
} from "./bookcase";
import { cleanTag, knownSpelling, tagIndex, tagProblem, tagsLine, tagSuggestions, type TagCount } from "./book-tags";
import type { MissingBook } from "./series-shelf";
import { ask, type SharedCases } from "./shared-cases-ask";
import { fitWithin, staleUploads, uploadedCoverPath, uploadedCoverPrefix } from "./uploaded-covers";

// The rules of the Library (shared-cases.ts says what these are for).

/** A book as Android's rules know it. */
interface LibraryBook {
  id: string;
  status: BookcaseStatus;
  updatedAt: string;
  finishedOn: string | null;
  title: string;
  subtitle: string | null;
  authors: string[];
  rating: number | null;
  percent: number;
  libraryPlace: number;
  readPlace: number;
  comicKind: string | null;
  ownGenre: string | null;
  subjects: string[];
  bookSeries: string | null;
  bookPosition: number | null;
  bookCount: number | null;
  ownSeries: string | null;
  ownPosition: number | null;
  titleSeries: { name: string; position: number | null; count: number | null } | null;
  stackId: string | null;
  stackPlace: number;
}

const book = (id: string, status: BookcaseStatus, title: string, author: string | null, over: Partial<LibraryBook> = {}): LibraryBook => ({
  id,
  status,
  updatedAt: "2026-06-01T00:00:00+00:00",
  finishedOn: null,
  title,
  subtitle: null,
  authors: author == null ? [] : [author],
  rating: null,
  percent: status === "finished" ? 100 : 0,
  libraryPlace: 0,
  readPlace: 0,
  comicKind: null,
  ownGenre: null,
  subjects: [],
  bookSeries: null,
  bookPosition: null,
  bookCount: null,
  ownSeries: null,
  ownPosition: null,
  titleSeries: null,
  stackId: null,
  stackPlace: 0,
  ...over,
});

const stormlight = (bookPosition: number | null, over: Partial<LibraryBook> = {}): Partial<LibraryBook> => ({
  bookSeries: "The Stormlight Archive",
  bookPosition,
  bookCount: 10,
  subjects: ["fantasy"],
  ...over,
});

const inDune = (bookPosition: number, over: Partial<LibraryBook> = {}): Partial<LibraryBook> => ({ bookSeries: "Dune", bookPosition, bookCount: 6, subjects: ["science-fiction"], ...over });

const LIBRARIES: Record<string, LibraryBook[]> = {
  big: [
    book("words", "reading", "Words of Radiance", "Brandon Sanderson", { ...stormlight(2), percent: 41.8, updatedAt: "2026-12-20T00:00:00+00:00" }),
    book("emma", "reading", "Emma", "Jane Austen", { percent: 5, rating: 8, subjects: ["classics", "romance"], updatedAt: "2026-12-21T00:00:00+00:00", libraryPlace: 2 }),
    book("kings", "finished", "The Way of Kings", "Brandon Sanderson", { ...stormlight(1), rating: 10, finishedOn: "2025-03-02", updatedAt: "2025-03-02T00:00:00+00:00", readPlace: 1 }),
    book("edge", "finished", "Edgedancer", "Brandon Sanderson", { ...stormlight(2.5), rating: 7, finishedOn: "2025-04-02", updatedAt: "2025-04-02T00:00:00+00:00", libraryPlace: 3 }),
    book("arcanum", "want_to_read", "Arcanum Unbounded", "Brandon Sanderson", { ...stormlight(null), updatedAt: "2026-02-01T00:00:00+00:00" }),
    book("forest", "finished", "The Dark Forest (The Three-Body Problem Series, 2)", "Cixin Liu", { finishedOn: "2026-02-02", subjects: ["science-fiction"], readPlace: 2 }),
    book("body", "finished", "The Three-Body Problem", "Cixin Liu", {
      finishedOn: "2026-01-02",
      subjects: ["science-fiction"],
      titleSeries: { name: "The Three-Body Problem Series", position: 1, count: null },
    }),
    book("eyre", "finished", "Jane Eyre", "Charlotte Brontë", { rating: 9, finishedOn: "2026-05-05", subjects: ["classics"] }),
    book("villette", "finished", "Villette", "charlotte brontë", { finishedOn: "2026-05-05", subjects: ["classics"], updatedAt: "2026-05-06T00:00:00+00:00" }),
    book("persuasion", "finished", "Persuasion", "Jane Austen", { finishedOn: null, rating: 9, libraryPlace: 1 }),
    book("beowulf", "finished", "beowulf", null, { finishedOn: null }),
    book("blank", "finished", "An Untitled Book", "  ", { rating: 1, finishedOn: "2024-12-31" }),
    book("maus", "finished", "Maus", "Art Spiegelman", { comicKind: "graphic_novel", rating: 10, finishedOn: "2024-01-01" }),
    book("saga", "want_to_read", "Saga, Volume One", "Brian K. Vaughan", { comicKind: "collection", bookSeries: "Saga", bookPosition: 1, libraryPlace: 1 }),
    book("own", "finished", "A Closed and Common Orbit", "Becky Chambers", { ownSeries: "Wayfarers", ownPosition: 2, bookSeries: "Something else", ownGenre: "science-fiction", finishedOn: "2026-08-01" }),
    book("none", "finished", "The Hobbit", "J. R. R. Tolkien", { ownSeries: "", bookSeries: "Middle-earth", bookPosition: 0, ownGenre: "nonsense", subjects: ["nonsense", "adventure"], finishedOn: "2026-08-02", rating: 6 }),
    book("hobbit", "want_to_read", "Hobbit, the Game", "Ursula K. Le Guin", { updatedAt: "2026-03-01T00:00:00+00:00", libraryPlace: 2 }),
    book("elan", "want_to_read", "Élan Vital", "Ursula K. Le Guin", { updatedAt: "2026-03-02T00:00:00+00:00", rating: 4 }),
    book("elbow", "want_to_read", "Elbow Room", "James Alan McPherson", { updatedAt: "2026-03-02T00:00:00+00:00" }),
    book("oil", "did_not_finish", "Oil!", "Upton Sinclair", { percent: 12, rating: 2, updatedAt: "2026-01-02T00:00:00+00:00" }),
    book("oath", "did_not_finish", "1984", "George Orwell", { percent: 30, updatedAt: "2026-01-03T00:00:00+00:00", libraryPlace: 1 }),
  ],
  "one series, read": [
    book("a", "finished", "A Wizard of Earthsea", "Ursula K. Le Guin", { bookSeries: "Earthsea", bookPosition: 1, bookCount: 2, finishedOn: "2026-01-01" }),
    book("b", "finished", "The Tombs of Atuan", "Ursula K. Le Guin", { bookSeries: "Earthsea Cycle", bookPosition: 2, bookCount: 2, finishedOn: "2026-01-02" }),
  ],
  // "years" and "alone" are stacks of your own, "dune" is one that is exactly a series, and "gone" has no name here.
  stacks: [
    book("messiah", "finished", "Dune Messiah", "Frank Herbert", { ...inDune(2), finishedOn: "2026-02-01", stackId: "dune", readPlace: 3 }),
    book("dune", "finished", "Dune", "Frank Herbert", { ...inDune(1), finishedOn: "2025-11-01", stackId: "dune", readPlace: 1 }),
    book("children", "reading", "Children of Dune", "Frank Herbert", inDune(3)),
    book("god", "want_to_read", "God Emperor of Dune", "Frank Herbert", { ...inDune(4), libraryPlace: 2 }),
    book("heretics", "want_to_read", "Heretics of Dune", "Frank Herbert", { ...inDune(5), libraryPlace: 1 }),
    book("emma", "finished", "Emma", "Jane Austen", { finishedOn: "2026-05-01", subjects: ["classics"], stackId: "years", readPlace: 2 }),
    book("persuasion", "finished", "Persuasion", "Jane Austen", { finishedOn: "2024-05-01", subjects: ["classics"], stackId: "years" }),
    book("maus", "finished", "Maus", "Art Spiegelman", { finishedOn: null, comicKind: "graphic_novel", stackId: "years" }),
    book("eyre", "finished", "Jane Eyre", "Charlotte Brontë", { finishedOn: "2025-06-01", subjects: ["classics"] }),
    book("oil", "did_not_finish", "Oil!", "Upton Sinclair", { stackId: "alone" }),
    book("saga", "want_to_read", "Saga, Volume One", "Brian K. Vaughan", { bookSeries: "Saga", bookPosition: 1, comicKind: "collection", stackId: "wishes", stackPlace: 2 }),
    book("elan", "want_to_read", "Élan Vital", "Ursula K. Le Guin", { stackId: "wishes", stackPlace: 1, updatedAt: "2026-07-01T00:00:00+00:00" }),
    book("elbow", "want_to_read", "Elbow Room", "James Alan McPherson", { stackId: "wishes", libraryPlace: 3 }),
    book("lost", "want_to_read", "Lost Horizon", "James Hilton", { stackId: "gone" }),
    book("found", "want_to_read", "Foundling", "Diane Setterfield", { stackId: "gone" }),
    book("orbit", "finished", "A Closed and Common Orbit", "Becky Chambers", { ownSeries: "wayfarers", ownPosition: 2, finishedOn: "2026-08-01" }),
    book("planet", "finished", "The Long Way to a Small, Angry Planet (Wayfarers, #1)", "Becky Chambers", { finishedOn: "2023-08-01" }),
  ],
  "nothing read": [book("a", "want_to_read", "Dune", "Frank Herbert", { subjects: ["science-fiction"] })],
  "no groups": [book("a", "finished", "Dune", "Frank Herbert", { finishedOn: "2026-01-01" })],
  empty: [],
};

const MISSING: Record<string, MissingBook[]> = {
  stormlightarchive: [
    { id: "oathbringer", title: "Oathbringer", cover_url: "https://covers.example/3.jpg", position: 3 },
    { id: "kings again", title: "The Way of Kings, Part One", cover_url: null, position: 1 },
    { id: "same title", title: "EDGEDANCER", cover_url: null, position: null },
    { id: "warbreaker", title: "Warbreaker", cover_url: null, position: null },
  ],
  earthsea: [{ id: "shore", title: "The Farthest Shore", cover_url: null, position: 3 }],
};

const SHELVES: ArrangeShelf[] = [
  { id: "s1", name: "Lent out", entryIds: ["emma", "gone", "maus", "eyre"] },
  { id: "s2", name: "Empty", entryIds: ["gone"] },
  { id: "s3", name: "Favorites", entryIds: ["maus", "elan", "kings"] },
];

function entry(b: LibraryBook): BookcaseEntry {
  return {
    id: b.id,
    status: b.status,
    rating: b.rating,
    finished_on: b.finishedOn,
    updated_at: b.updatedAt,
    progress_percent: b.percent,
    library_position: b.libraryPlace,
    read_position: b.readPlace,
    series_name: b.ownSeries,
    series_position: b.ownPosition,
    title_series: b.titleSeries,
    genre: b.ownGenre,
    stack_id: b.stackId,
    stack_position: b.stackPlace,
    book: {
      title: b.title,
      subtitle: b.subtitle,
      authors: b.authors,
      series_name: b.bookSeries,
      series_position: b.bookPosition,
      series_count: b.bookCount,
      comic_kind: b.comicKind,
      subjects: b.subjects,
    },
  };
}

const STACKS: Record<string, string> = { dune: "Dune, again", years: "Comfort reads", alone: "By itself", wishes: "Wishes" };
const STACK_SHELVES: ArrangeShelf[] = [{ id: "s1", name: "Lent out", entryIds: ["emma", "persuasion", "dune", "messiah", "elan"] }];

interface Laid {
  arrangement: string;
  /** Without these, as a filter leaves them out. */
  without: string[];
}

/** The books of a stack, and in what order they are given. */
const STACKED: string[][] = [
  ["messiah", "dune"],
  ["god", "heretics", "dune"],
  ["emma", "persuasion", "maus"],
  ["eyre", "emma"],
  ["saga", "elan", "elbow"],
  ["elbow", "lost", "found"],
  ["orbit", "planet"],
  ["planet"],
  ["god", "heretics"],
  ["maus"],
  [],
];
const stacked = (ids: string[]) => ids.map((id) => entry(LIBRARIES.stacks.find((b) => b.id === id)!));

interface Arranged {
  library: string;
  arrangement: string;
  missing: boolean;
  shelves: boolean;
}

const LANDINGS = [0, 0.33, 0.34, 0.35, 0.36, 0.49, 0.5, 0.64, 0.65, 0.66, 0.67, 1].flatMap((x) =>
  [0, 0.25, 0.26, 0.34, 0.49, 0.5, 0.66, 0.67, 0.74, 0.75, 1].flatMap((y) => [false, true].flatMap((inList) => [false, true].map((canStack) => ({ x, y, inList, canStack })))),
);

const DROP_SECTIONS = [
  "reading", "want_to_read", "did_not_finish", "finished", "finished-undated", "finished-2027", "finished-2026", "finished-2024", "finished-2023",
  "series-dune", "series", "standalone", "author-frank-herbert", "genre-classics", "shelf-s1", "unshelved",
];

const CARRIED: { status: BookcaseStatus; finishedOn: string | null }[] = [
  { status: "reading", finishedOn: null },
  { status: "want_to_read", finishedOn: null },
  { status: "did_not_finish", finishedOn: "2026-03-01" },
  { status: "finished", finishedOn: null },
  { status: "finished", finishedOn: "2024-02-29" },
  { status: "finished", finishedOn: "2026-12-24" },
  { status: "finished", finishedOn: "2026-01-05" },
];

const arrangements = (stacks: readonly boolean[]) =>
  ARRANGEMENTS.flatMap((by) => (ordersFor(by).length > 0 ? ordersFor(by) : INSIDE_ORDERS.slice(0, 2)).flatMap((order) => stacks.map((stackSeries) => serializeArrangement({ by, order, stackSeries }))));

const plain = (arrangement: LibraryArrangement) => ({ by: arrangement.by, order: arrangement.order, stackSeries: arrangement.stackSeries });

const FILTERED = ["big"] as const;

const FAMILY = "\u{1F468}\u200D\u{1F469}\u200D\u{1F467}";
const TYPED_TAGS = [
  "",
  " , ,, ",
  "Beach",
  "  comfort \t read\n",
  "a, b,c",
  "borrowed\u00a0from  Mom",
  "exactly twenty-four long!",
  "exactly twenty-five long!!",
  "ends at a space, and more words",
  "éclair and other very sweet things",
  FAMILY.repeat(6),
  `${"x".repeat(22)}${FAMILY}`,
];
const TAGS: Record<string, string[]> = {
  a: ["Beach", "comfort read"],
  b: ["beach", "Éclair", " , "],
  c: ["Beach", "borrowed from Mom", "zoo", "Zoo"],
  d: [],
  e: [" , "],
  f: ["éclair", "ÉCLAIR", "Apple"],
};
/** More than "Add books" shows before you type. */
const MANY = Array.from({ length: 34 }, (_, i) => ({ id: `b${i + 1}`, book: { title: `Harbor ${i + 1}`, authors: [i % 2 ? "Ida Moss" : "Ines Duarte"], series_name: null } }));

const ALL_TAGS: TagCount[] = tagIndex(TAGS).all;

/** Where one reader's own cover pictures are. */
const COVERS = uploadedCoverPrefix("https://made-up.supabase.co", "u1");

export const LIBRARY_CASES: Record<string, SharedCases> = {
  // How the website's `localeCompare` puts titles and names in order.
  sorting: ask(
    "src/domain/bookcase.ts",
    [
      ["emma", "Emma", "Élan", "elan", "Elbow", "éclair", "Zoo", "1984", "11/22/63", "9", "(500) Days", "“Quoted”", "'Salem's Lot", "Ångström", "apple", "Apple pie", "applesauce"],
      ["le guin ursula", "le guin, ursula", "leguin", "le-guin", "le  guin", "Le Guin"],
      ["", " ", "a", "A", "á", "Á", "ab", "aB", "Ab"],
      ["What If?", "What If", "What If: 2", "What If! No", "What If… Yes", "What If & Why", "C# in Depth", "C in Depth", "C++"],
    ],
    (words) => [...words].sort((a, b) => a.localeCompare(b, "en")),
  ),

  "library-books": ask("src/domain/bookcase.ts", Object.keys(LIBRARIES), (name) => LIBRARIES[name]),
  "library-shelves": ask("src/domain/arrangement.ts", ["shelves"], () => SHELVES),
  "library-missing": ask("src/domain/series-shelf.ts", Object.keys(MISSING), (key) => MISSING[key].map(({ id, title, cover_url, position }) => ({ id, title, coverUrl: cover_url, position }))),

  "library-arranged": ask(
    "src/domain/arrangement.ts",
    [
      ...arrangements([false, true]).map((arrangement): Arranged => ({ library: "big", arrangement, missing: false, shelves: true })),
      ...["series.recent.0", "series.recent.1"].map((arrangement): Arranged => ({ library: "big", arrangement, missing: true, shelves: false })),
      ...Object.keys(LIBRARIES)
        .slice(1)
        .flatMap((library) => arrangements([false]).map((arrangement): Arranged => ({ library, arrangement, missing: true, shelves: false }))),
    ],
    (q) =>
      arrangedSections(LIBRARIES[q.library].map(entry), parseArrangement(q.arrangement), { missing: q.missing ? MISSING : {}, shelves: q.shelves ? SHELVES : [] }).map((s) => ({
        key: s.key,
        title: s.title,
        ids: s.entries.map((e) => e.id),
        series: s.series ? { key: s.series.key, summary: s.series.summary, missing: s.series.missing.map((m) => m.id) } : null,
        count: s.count ?? null,
      })),
  ),

  "stack-layouts": ask(
    "src/domain/bookcase.ts",
    [
      ...arrangements([false, true]).map((arrangement): Laid => ({ arrangement, without: [] })),
      ...["status.mine.0", "year.mine.0", "year.mine.1"].flatMap((arrangement) => [["maus", "emma"], ["dune"]].map((without): Laid => ({ arrangement, without }))),
    ],
    ({ arrangement, without }) => {
      const by = parseArrangement(arrangement);
      const books = LIBRARIES.stacks.filter((b) => !without.includes(b.id)).map(entry);
      const sections = arrangedSections(books as (BookcaseEntry & { id: string })[], by, { missing: {}, shelves: STACK_SHELVES });
      const layout = libraryLayout(sections, STACKS, { stackSeries: normalizeArrangement(by).stackSeries });
      return sections.map((s) => ({
        key: s.key,
        items: layout[s.key].items.map((item) =>
          item.kind === "book" ? { book: item.entry.id } : { stack: item.series ? null : item.id, series: item.series ?? null, name: item.name, books: item.entries.map((e) => e.id) },
        ),
        elsewhere: layout[s.key].elsewhere.map((e) => ({ stack: e.series ? null : e.id, series: e.series ?? null, name: e.name, count: e.count, home: e.home })),
      }));
    },
  ),
  "stack-books": ask("src/domain/bookcase.ts", STACKED, (ids) => {
    const books = stacked(ids);
    return { order: stackOrder(books).map((e) => (e as { id?: string }).id), years: stackYears(books), name: stackName(books), series: sharedSeries(books) };
  }),
  "stack-years": ask("src/domain/bookcase.ts", [["1999-12-31", "2003-01-01"], ["2003-01-01", "2024-02-02", null], ["2024-01-01", "2024-02-02"], [null], []], (days) =>
    stackYears(days.map((finished_on) => ({ status: "finished", finished_on }))),
  ),
  "stack-elsewhere": ask(
    "src/domain/bookcase.ts",
    [
      { count: 3, alone: false, home: "Read in 2026", kind: null as BookcaseKind | null },
      { count: 1, alone: true, home: "Read in 2026", kind: null as BookcaseKind | null },
      { count: 2, alone: true, home: null, kind: "comics" as const },
      { count: 1, alone: true, home: null, kind: "comics" as const },
    ],
    ({ count, alone, home, kind }) => elsewhereLabel({ id: "d", name: "Dune", count, home: "finished-2026" }, alone, home, kind),
  ),
  // Each edge of the middle of a cover, and of a list's row.
  "drag-landings": ask("src/domain/bookcase.ts", LANDINGS, ({ x, y, inList, canStack }) => dropIntent(x, y, inList, canStack)),
  "drag-takes": ask("src/domain/bookcase.ts", DROP_SECTIONS, sectionTakesDrops),
  "drag-moves": ask(
    "src/domain/bookcase.ts",
    DROP_SECTIONS.flatMap((section) => CARRIED.map((carried) => ({ section, ...carried, today: "2027-02-10" }))),
    (q) => sectionDrop(q.section, { status: q.status, finished_on: q.finishedOn }, q.today),
  ),
  "stack-fans": ask("src/domain/bookcase.ts", [0, 1, 2, 3], stackFan),

  "library-choices": ask("src/domain/arrangement.ts", ["choices"], () => ({
    by: ARRANGEMENTS.map((by) => ({ key: by, label: ARRANGE_LABELS[by], orders: [...ordersFor(by)] })),
    orders: INSIDE_ORDERS.map((order) => ({ key: order, label: INSIDE_ORDER_LABELS[order] })),
    kinds: KINDS.map((kind) => ({ key: kind, label: KIND_LABELS[kind] })),
  })),

  "library-arrangement": ask("src/domain/arrangement.ts", [null, "", "status", "nonsense.title.1", "year.nonsense.1", "genre.mine.0", "author.rating", "series.mine.1", ...arrangements([false, true])], (raw) => {
    const arrangement = parseArrangement(raw);
    const offer = orderOffer(arrangement);
    return {
      arrangement: plain(arrangement),
      text: serializeArrangement(arrangement),
      normal: plain(normalizeArrangement(arrangement)),
      offer: offer ? { why: offer.why, button: offer.button, to: serializeArrangement(offer.arrangement), places: offer.places } : null,
    };
  }),

  "library-filter": ask(
    "src/domain/bookcase.ts",
    FILTERED.flatMap((library) => [
      ...["", "   ", "!?", "bronte", "BRONTË jane", "way kings", "kings way", "stormlight", "wayfarers", "something else", "middle earth", "austen emma dune", "1984", "élan", "three-body", "j r r"].map((query) => ({
        library,
        query,
        status: null as BookcaseStatus | null,
        kind: null as BookcaseKind | null,
      })),
      { library, query: "", status: "finished" as const, kind: null },
      { library, query: "", status: null, kind: "comics" as const },
      { library, query: "", status: null, kind: "books" as const },
      { library, query: "austen", status: "reading" as const, kind: "books" as const },
      { library, query: "maus", status: "want_to_read" as const, kind: null },
    ]),
    (q) => filterEntries(LIBRARIES[q.library].map(entry), q).map((e) => e.id),
  ),

  "library-kinds": ask(
    "src/domain/bookcase.ts",
    [
      { comics: 0, books: 0, picked: null },
      { comics: 2, books: 0, picked: null },
      { comics: 0, books: 2, picked: null },
      { comics: 1, books: 1, picked: null },
      { comics: 0, books: 2, picked: "comics" as const },
    ],
    (q) => offersKindFilter([...Array(q.comics).fill({ book: { title: "", authors: [], comic_kind: "issue" } }), ...Array(q.books).fill({ book: { title: "", authors: [] } })], q.picked),
  ),

  "library-folds": ask(
    "src/domain/bookcase.ts",
    [
      { folded: [], key: "reading", fold: true },
      { folded: ["reading", "finished"], key: "reading", fold: true },
      { folded: ["reading", "finished"], key: "reading", fold: false },
      { folded: ["finished"], key: "reading", fold: false },
      { folded: Array.from({ length: 60 }, (_, i) => `finished-${i}`), key: "reading", fold: true },
    ],
    (q) => toggleCollapsed(q.folded, q.key, q.fold),
  ),

  "own-shelf-orders": ask("src/domain/bookcase.ts", ["custom", null, "", "nonsense", ...SORTS], (kept) => {
    const sort = parseSort(kept, true);
    return { key: sort, label: SORT_LABELS[sort], note: sort === "custom" ? null : SORT_NOTES[sort], button: USE_MY_ORDER };
  }),
  "own-shelf-sorts": ask(
    "src/domain/bookcase.ts",
    Object.keys(LIBRARIES).flatMap((library) => SORTS.map((sort) => ({ library, sort }))),
    ({ library, sort }) => sortEntries(LIBRARIES[library].map(entry), sort).map((e) => e.id),
  ),
  "own-shelf-names": ask(
    "src/domain/bookcase.ts",
    ["", "   ", "\u00a0", "Cozy", "  Cozy \n fantasy ", "FAVORITES", " favorites ", "\u00c9t\u00e9", "\u00e9T\u00c9", "a".repeat(60), "a".repeat(61), FAMILY, FAMILY.repeat(8)].map((typed) => ({ typed, taken: ["Favorites", "\u00e9t\u00e9 "] })),
    ({ typed, taken }) => {
      const checked = validateShelfName(typed, taken);
      return "name" in checked ? { name: checked.name, wrong: null } : { name: null, wrong: checked.error };
    },
  ),
  "own-shelf-picks": ask(
    "src/domain/add-to-shelf.ts",
    [
      { typed: "", opened: [], fromCatalog: [] },
      { typed: " ", opened: ["b2", "b4"], fromCatalog: [] },
      { typed: "h", opened: ["b2"], fromCatalog: ["b1"] },
      { typed: "harbor", opened: ["b2"], fromCatalog: [] },
      { typed: "harbor 3", opened: [], fromCatalog: ["b3"] },
      { typed: "moss", opened: [], fromCatalog: [] },
      { typed: "zz", opened: [], fromCatalog: [] },
    ],
    ({ typed, opened, fromCatalog }) => libraryPicks(typed, MANY, { opened: new Set(opened), fromCatalog: new Set(fromCatalog) }).map((e) => e.id),
  ),
  "own-shelf-library": ask("src/domain/add-to-shelf.ts", ["many"], () => MANY.map((e) => ({ id: e.id, title: e.book.title, authors: e.book.authors }))),

  "tags-clean": ask("src/domain/book-tags.ts", TYPED_TAGS, cleanTag),
  "tags-problem": ask(
    "src/domain/book-tags.ts",
    [
      { typed: "  ", onBook: [] },
      { typed: "beach", onBook: ["Beach"] },
      { typed: "Beach", onBook: ["zoo"] },
      { typed: "new", onBook: "abcdefghij".split("") },
      { typed: "A", onBook: "abcdefghij".split("") },
      { typed: "new", onBook: "abcdefghi".split("") },
    ],
    ({ typed, onBook }) => tagProblem(typed, onBook),
  ),
  "tags-index": ask("src/domain/book-tags.ts", [TAGS, {}], (raw) => {
    const { byEntry, all } = tagIndex(raw);
    return { byBook: byEntry, all };
  }),
  "tags-suggest": ask(
    "src/domain/book-tags.ts",
    [
      { onBook: [], typed: "", limit: 8 },
      { onBook: ["beach"], typed: "", limit: 8 },
      { onBook: [], typed: "", limit: 2 },
      { onBook: [], typed: "  MO ", limit: 8 },
      { onBook: ["ZOO"], typed: "z", limit: 8 },
    ],
    ({ onBook, typed, limit }) => tagSuggestions(ALL_TAGS, onBook, typed, limit),
  ),
  "tags-spelling": ask("src/domain/book-tags.ts", ["beach", "BEACH ", "mom", "ÉCLAIR", "eclair", "New one"], (typed) => knownSpelling(ALL_TAGS, typed)),
  "tags-line": ask("src/domain/book-tags.ts", [[], ["Beach"], ["comfort read", "beach"]], tagsLine),
  "cover-path": ask("src/domain/uploaded-covers.ts", [{ me: "u1", bookId: "b1", now: 1735545600123 }], ({ me, bookId, now }) => uploadedCoverPath(me, bookId, now)),
  "cover-fit": ask(
    "src/domain/uploaded-covers.ts",
    [
      [3024, 4032],
      [4000, 3000],
      [600, 900],
      [1800, 1800],
      [1801, 7],
      [9000, 2],
      [2701, 1799],
    ] satisfies [number, number][],
    ([width, height]) => fitWithin(width, height),
  ),
  "cover-stale": ask(
    "src/domain/uploaded-covers.ts",
    [
      { files: ["a.jpg", "b.jpg"], used: [`${COVERS}b.jpg`, null, "https://covers.openlibrary.org/b/id/1-L.jpg"] },
      { files: ["a.jpg"], used: [uploadedCoverPrefix("https://made-up.supabase.co", "u2") + "a.jpg"] },
      { files: [], used: [`${COVERS}a.jpg`] },
      { files: ["a.jpg", "b.jpg"], used: [] },
    ],
    ({ files, used }) => staleUploads(files, used, COVERS),
  ),
};

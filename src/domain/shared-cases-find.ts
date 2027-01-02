import { knownLabel } from "./book-search";
import { authorLife, authorSpace, AUTHOR_SORTS, placeInSeries, readInSeries, seriesTileLabel, sortTiles, tileSpoken, upNextLine, type AuthorShelfEntry } from "./author-page";
import type { AuthorBook } from "./author-catalog";
import { authorKey, authorLine, authorMatch, booksByAuthor, isOpenLibraryAuthorKey, libraryAuthors, mergeAuthors, type Author } from "./author-search";
import { readLine } from "./awards";
import { comicLabel, comicSeriesLine, issuesThrough, SERIES_ADD_STATUSES, seriesAddedMessage, seriesTitle, type ComicIssue, type ComicKind, type ComicSeries } from "./comics";
import { dismissedNote, LENGTHS } from "./discovery";
import { getACopy, NO_SOURCES } from "./get-a-copy";
import { canGive, printGift } from "./give-a-book";
import { NO_REFERRALS } from "./referrals";
import {
  PICK_VOTE_DEFAULT_HOURS,
  PICK_VOTE_INVITE,
  PICK_VOTE_LENGTHS,
  PICK_VOTE_MAX,
  PICK_VOTE_MIN,
  PICK_VOTE_NOTE,
  PICK_VOTE_TITLE,
  pickVoteAddress,
  pickVoteLeaders,
  pickVoteProblem,
  pickVoteResult,
  pickVoteTimeLeft,
  showsCounts,
  votesLabel,
} from "./pick-vote";
import { addRestLabel, librarySeries, mergeSeries, numberedTitle, rankSeries, seriesCountLine, seriesLine, seriesSpace, type SeriesResult } from "./series-search";
import { bookKey, LIBRARY_STATUS_LABELS, matchClubs, matchLibrary, matchPlaces, matchScore, rememberSearch, SEARCH_PLACES, searchWords, withoutShown } from "./search";
import { ask, type SharedCases } from "./shared-cases-ask";
import { shelveNotice } from "./shelve";
import { authorOfTop, authorScore, foundScore, TOP_KINDS, topResults, withAuthorOfTop, type TopKind } from "./top-results";

// The rules of finding and adding a book (shared-cases.ts says what these are for).

const shelved = (id: string, title: string, authors: string[], series: string | null = null) => ({ id, book: { title, authors, series_name: series } });

const SHELF = [
  shelved("talisman", "The Talisman", ["Stephen King", "Peter Straub"]),
  shelved("sleep", "Doctor Sleep", ["Stephen King"], "The Shining"),
  shelved("eyre", "Jane Eyre", ["Charlotte Brontë"]),
  shelved("villette", "Villette", ["Charlotte Bronte"]),
  shelved("history", "A Brief History of Time", ["Stephen Hawking"]),
  shelved("kings", "The Way of Kings", ["Brandon Sanderson"], "The Stormlight Archive"),
  shelved("king", "King", ["Ann Lee"]),
  shelved("nobody", "Beowulf", []),
  shelved("blank", "Untitled", ["  "]),
  shelved("jk", "Harry Potter and the Goblet of Fire", ["J. K. Rowling"], "Harry Potter"),
];

const author = (name: string, over: Partial<Author> = {}): Author => ({ name, openLibraryKey: null, years: null, topWork: null, photoUrl: null, ...over });

const CATALOG: Author[] = [
  author("STEPHEN KING", { openLibraryKey: "OL2162284A", years: "1947–", topWork: "It", reads: 90_000, photoUrl: "https://covers.openlibrary.org/a/olid/OL2162284A-M.jpg?default=false" }),
  author("Stephen Crane", { openLibraryKey: "OL23919A", years: "1871–1900", topWork: "The Red Badge of Courage" }),
  author("Stephen Fry"),
];

/** Android has these pages by now; the rest join as they're built. */
const PLACES_HERE = ["import", "settings", "theme", "make-it-yours", "discover", "awards", "stats", "numbers", "goal", "whats-new", "new-club"];

type Status = "reading" | "want_to_read" | "finished" | "did_not_finish";

interface Mine {
  id: string;
  status: Status;
  title: string;
  rating?: number;
  pages?: number;
  ownPages?: number;
  year?: number;
  cover?: boolean;
  series?: string | null;
  position?: number;
  ownSeries?: string;
  count?: number;
}

const mine = (m: Mine): AuthorShelfEntry =>
  ({
    id: m.id,
    status: m.status,
    updated_at: "2026-12-01T00:00:00Z",
    rating: m.rating ?? null,
    total_pages: m.ownPages ?? null,
    series_name: m.ownSeries ?? null,
    series_position: null,
    book: {
      id: `book-${m.id}`,
      title: m.title,
      subtitle: null,
      authors: ["Stephen King"],
      cover_url: m.cover === false ? null : `https://covers.example/${m.id}.jpg`,
      page_count: m.pages ?? null,
      published_year: m.year ?? null,
      series_name: m.series ?? null,
      series_position: m.position ?? null,
      series_count: m.count ?? null,
    },
  }) as AuthorShelfEntry;

const theirs = (title: string, over: Partial<AuthorBook> = {}): AuthorBook => ({
  title,
  subtitle: null,
  authors: ["Stephen King"],
  coverUrl: `https://covers.example/${title.replace(/\W+/g, "-").toLowerCase()}.jpg`,
  publishedYear: null,
  pageCount: null,
  isbn13: null,
  openLibraryId: `OL${title.length}${title.charCodeAt(title.length - 1)}W`,
  googleBooksId: null,
  ...over,
});

const TOWER = "The Dark Tower";
const TOWER_BOOKS = [
  theirs("The Gunslinger", { seriesName: TOWER, seriesPosition: 1, publishedYear: 1982 }),
  theirs("The Drawing of the Three", { seriesName: TOWER, seriesPosition: 2, publishedYear: 1987 }),
  theirs("The Waste Lands", { seriesName: TOWER, seriesPosition: 3, publishedYear: 1991 }),
  theirs("The Wind Through the Keyhole", { seriesName: TOWER, seriesPosition: 4.5, publishedYear: 2012 }),
  theirs("A Dark Tower Companion", { seriesName: TOWER }),
];

const SPACES: { mine: AuthorShelfEntry[]; catalog: AuthorBook[] }[] = [
  { mine: [], catalog: [] },
  { mine: [], catalog: [theirs("It", { publishedYear: 1986 }), theirs("Misery", { coverUrl: null }), theirs("The Stand", { openLibraryId: null, isbn13: "9780307743688" }), theirs("Carrie", { openLibraryId: null })] },
  // Half a series read, and one book by its own.
  {
    mine: [
      mine({ id: "waste", status: "want_to_read", title: "The Waste Lands", series: TOWER, position: 3 }),
      mine({ id: "gun", status: "finished", title: "The Gunslinger", rating: 9, pages: 224, year: 2003, series: "The Dark Tower Series", position: 1, count: 8 }),
      mine({ id: "it", status: "did_not_finish", title: "It", rating: 4, pages: 1138, cover: false }),
    ],
    catalog: [theirs("It", { publishedYear: 1986 }), ...TOWER_BOOKS],
  },
  // All read, the copy's own page count first, and a whole band of covers.
  {
    mine: TOWER_BOOKS.map((b, i) => mine({ id: `t${i}`, status: "finished", title: b.title, rating: 7 + (i % 2), pages: 300, ownPages: i === 0 ? 250 : undefined, series: TOWER, position: b.seriesPosition ?? undefined })),
    catalog: [...TOWER_BOOKS, theirs("Duma Key", { bookId: "book-duma", shelf: "want_to_read" })],
  },
  // One you're in the middle of leads, one you gave up on suggests nothing, and "not in a series" is kept.
  {
    mine: [
      mine({ id: "mm", status: "did_not_finish", title: "Mr. Mercedes", series: "Bill Hodges", position: 1 }),
      mine({ id: "draw", status: "reading", title: "The Drawing of the Three" }),
      mine({ id: "gun", status: "finished", title: "The Gunslinger", ownSeries: "" }),
    ],
    catalog: [theirs("Finders Keepers", { seriesName: "Bill Hodges", seriesPosition: 2 }), ...TOWER_BOOKS, theirs("Another Gunslinger", { seriesName: TOWER, seriesPosition: 3 })],
  },
];

/** A line of Search's one list. */
const top = (kind: TopKind, ...entries: [item: string, score: number, own?: boolean][]) => ({ kind, entries: entries.map(([item, score, own]) => ({ item, score, own: own ?? false })) });
const named = (name: string, score: number, own = false) => ({ item: { name }, score, own });

const by = (name: string, title: string, over: Partial<AuthorBook> = {}) => theirs(title, { ...over, authors: [name] });
const owned = (name: string, copy: Mine): AuthorShelfEntry => {
  const entry = mine(copy);
  return { ...entry, book: { ...entry.book, authors: [name] } };
};
const DUNE = "Dune";
const DUNE_BOOKS = [
  by("Frank Herbert", "Dune", { seriesName: DUNE, seriesPosition: 1, publishedYear: 1965 }),
  by("Frank Herbert", "Dune Messiah", { seriesName: "Dune Chronicles", seriesPosition: 2, publishedYear: 1969, coverUrl: null }),
  by("Frank Herbert", "Children of Dune", { seriesName: DUNE, seriesPosition: 3 }),
  by("Frank Herbert", "The Road to Dune", { seriesName: DUNE, seriesPosition: null }),
];
/** Series on a shelf: one with a gap, one of another writer by the same name, one of a single book, and none. */
const SERIES_SHELF: AuthorShelfEntry[] = [
  owned("Frank Herbert", { id: "messiah", status: "want_to_read", title: "Dune Messiah", series: "Dune", position: 2 }),
  owned("Frank Herbert", { id: "dune", status: "finished", title: "Dune", series: "Dune Series", position: 1, count: 6 }),
  owned("Stephen King", { id: "draw", status: "reading", title: "The Drawing of the Three", series: TOWER, position: 2 }),
  owned("Stephen King", { id: "gun", status: "finished", title: "The Gunslinger", series: TOWER }),
  owned("Brian Herbert", { id: "hunters", status: "finished", title: "Hunters of Dune", series: "Dune", position: 7 }),
  owned("Jane Austen", { id: "emma", status: "finished", title: "Emma" }),
  owned("Ann Lee", { id: "alone", status: "finished", title: "Dune Alone", series: "Dune Alone", position: 1 }),
  owned("Frank Herbert", { id: "out", status: "reading", title: "Children of Dune", series: "Dune", position: 3, ownSeries: "" }),
];
const series = (name: string, count: number, author: string | null, books: string[] = []): SeriesResult => ({
  key: name.toLowerCase().replace(/^the |[^a-z]/g, ""),
  name,
  author,
  count,
  books: books.map((title) => ({ title, authors: author ? [author] : [], coverUrl: null })),
});
const SERIES_FOUND = [
  series("Legends of Dune", 3, "Brian Herbert"),
  series("Dune", 8, "Frank Herbert", ["Dune", "Dune Messiah", "Children of Dune"]),
  series("Dune", 4, "Somebody Else"),
  series("Great Schools", 3, "Dune Smith"),
  series("Dune Alone", 1, null),
  series("Emma", 2, null),
];
const SERIES_PAGES = [
  { name: DUNE, author: "Frank Herbert", shelf: [], found: [] },
  { name: DUNE, author: "Frank Herbert", shelf: [], found: DUNE_BOOKS },
  { name: DUNE, author: "Frank Herbert", shelf: SERIES_SHELF, found: DUNE_BOOKS },
  { name: DUNE, author: null, shelf: SERIES_SHELF, found: [] },
  { name: "The Dune Chronicles", author: null, shelf: SERIES_SHELF, found: DUNE_BOOKS },
  // Your copy says no series, and somebody else's book sits where the catalog has one already.
  {
    name: DUNE,
    author: "Frank Herbert",
    shelf: [owned("Frank Herbert", { id: "plain", status: "finished", title: "DUNE" }), owned("Somebody Else", { id: "other", status: "finished", title: "Other Dune", series: DUNE, position: 2 }), owned("Somebody Else", { id: "same", status: "reading", title: "Dune Messiah" })],
    found: DUNE_BOOKS,
  },
  { name: DUNE, author: "Frank Herbert", shelf: [owned("Frank Herbert", { id: "known", status: "want_to_read", title: "Dune, the Deluxe Edition" })], found: [{ ...DUNE_BOOKS[0], bookId: "book-known" }, ...DUNE_BOOKS.slice(1)] },
];

const spaceOf = (q: (typeof SPACES)[number]) => authorSpace(q.mine, q.catalog, readInSeries(q.mine));

const issue = (number: string, position: number | null): ComicIssue => ({
  metronId: `m${number}`,
  metronSeriesId: "1",
  seriesName: "Saga (2012)",
  number,
  position,
  title: `Saga #${number}`,
  coverUrl: null,
  publishedYear: 2012,
  storeDate: null,
  kind: "issue",
  pageCount: null,
  authors: [],
  isbn13: null,
});

const run = (over: Partial<ComicSeries>): ComicSeries => ({ metronSeriesId: "1", name: "Saga (2012)", publisher: "Image Comics", yearBegan: 2012, yearEnd: null, issueCount: 72, kind: "issue", seriesType: null, ...over });

const KINDS: (ComicKind | null)[] = ["issue", "collected", "graphic_novel", "manga", null];
const VOTES = [[], [0, 0], [1, 3], [2, 2], [2, 2, 1], [null, null], [1200, 1]];
const votes = (counts: readonly (number | null)[]) => counts.map((n, i) => ({ id: `${i}`, title: `Book ${i + 1}`, authors: [], cover_url: null, votes: n }));
const NOW = "2026-12-29T12:00:00.000Z";
const STATUSES: Status[] = ["reading", "want_to_read", "finished", "did_not_finish"];

export const FIND_CASES: Record<string, SharedCases> = {
  "search-words": ask("src/domain/search.ts", ["Don't Panic!", "Éowyn’s Song", "  ", "J.R.R. Tolkien", "百年の孤独", "1984: a novel", "naïve–café", "C++"], searchWords),
  "search-score": ask(
    "src/domain/search.ts",
    [
      { query: "doctor sleep", title: "Doctor Sleep", others: [] },
      { query: "doctor sl", title: "Doctor Sleep", others: [] },
      { query: "sleep doc", title: "Doctor Sleep", others: [] },
      { query: "doc king", title: "Doctor Sleep", others: ["Stephen King", null] },
      { query: "ing", title: "Doctor Sleep", others: ["Stephen King"] },
      { query: "doctor who", title: "Doctor Sleep", others: [] },
      { query: "", title: "Doctor Sleep", others: [] },
      { query: "eowyn", title: "Éowyn", others: [] },
      { query: "!!", title: "!!", others: [] },
      { query: "spiderman", title: "Spider-Man", others: [] },
      { query: "spiderman blue", title: "Spider-Man: Blue", others: [] },
      { query: "spider man", title: "Spiderman", others: [] },
      { query: "spiderman", title: "Origins", others: ["Spider-Man"] },
      { query: "theme", title: "The Mexican", others: [] },
      { query: "hobbit", title: "The Hobbit", others: [] },
      { query: "the hob", title: "The Hobbit", others: [] },
      { query: "hobbit", title: "In the Hobbit", others: [] },
      { query: "a", title: "A", others: [] },
    ],
    ({ query, title, others }) => matchScore(query, title, others),
  ),
  "search-library": ask(
    "src/domain/search.ts",
    ["king", "stephen", "shining", "k", "zzz", "", "bronte", "the"].map((query) => ({ query, shelf: SHELF })),
    ({ query, shelf }) => matchLibrary(query, shelf, 3).map((e) => e.id),
  ),
  "search-clubs": ask(
    "src/domain/search.ts",
    ["worm", "fantasy", "book", "sea st", "zzz", ""].map((query) => ({
      query,
      clubs: [{ name: "Night Owls", description: "Fantasy, late." }, { name: "Book Worms", description: null }, { name: "Tidewater", description: "Sea stories and a book a month." }],
    })),
    ({ query, clubs }) => matchClubs(query, clubs).map((club) => club.name),
  ),
  "search-places": ask("src/domain/search.ts", ["import", "goodreads", "storygraph csv", "pulitzer", "disc", "recomm", "re", "book", "stats", "streak", "genre", "goal", "reading st", "settings", "whats new", "updates", "club", "start a", "new", ""], (query) =>
    matchPlaces(query, SEARCH_PLACES.filter((p) => PLACES_HERE.includes(p.id))).map(({ id, title }) => ({ id, title })),
  ),
  "search-without-shown": ask(
    "src/domain/search.ts",
    [
      {
        shown: [["DRACULA", "bram stoker"], ["Beowulf", null]] as [string, string | null][],
        results: [
          { title: "Dracula", authors: ["Bram Stoker"], shelf: "reading" },
          { title: "Dracula", authors: ["Bram Stoker"], shelf: null },
          { title: "Dracula's Guest", authors: ["Bram Stoker"], shelf: "finished" },
          { title: "Beowulf", authors: [], shelf: "finished" },
        ],
      },
    ],
    ({ shown, results }) => withoutShown(results, shown.map(([title, by]) => bookKey(title, by))).map((r) => `${r.title}/${r.shelf}`),
  ),
  "search-recent": ask(
    "src/domain/search.ts",
    [
      { recent: ["dune", "piranesi"], query: "  Piranesi " },
      { recent: ["dune"], query: "a" },
      { recent: ["dune"], query: "the   way of\tkings" },
      { recent: Array.from({ length: 8 }, (_, i) => `book ${i}`), query: "new" },
      { recent: [], query: "x".repeat(120) },
    ],
    ({ recent, query }) => rememberSearch(recent, query),
  ),
  "search-status": ask("src/domain/search.ts", [...STATUSES, "borrowed"], (status) => LIBRARY_STATUS_LABELS[status] ?? null),

  "search-known": ask(
    "src/domain/book-search.ts",
    [{ shelf: "reading", knownReaders: 3 }, { shelf: null, knownReaders: 0 }, { shelf: null, knownReaders: 1 }, { shelf: null, knownReaders: 4 }],
    knownLabel,
  ),

  "author-key": ask("src/domain/author-search.ts", ["J.R.R. Tolkien", "j r r tolkien", "Gabriel García Márquez", "Flann O'Brien", "…"], authorKey),
  "author-match": ask(
    "src/domain/author-search.ts",
    [
      ["jk rowling", "J. K. Rowling"],
      ["j k rowling", "JK Rowling"],
      ["jrr", "J.R.R. Tolkien"],
      ["jk rowling", "J. R. Rowling"],
      ["ing", "Stephen King"],
      ["j", "J. K. Rowling"],
      ["stephen king", "Stephen King"],
    ].map(([query, name]) => ({ query, name })),
    ({ query, name }) => authorMatch(query, name),
  ),
  "author-library": ask(
    "src/domain/author-search.ts",
    ["stephen", "bronte", "king", "straub", "", "jk"].map((query) => ({ query, shelf: SHELF })),
    ({ query, shelf }) => libraryAuthors(query, shelf).map(({ name, libraryCount }) => ({ name, libraryCount })),
  ),
  "author-merge": ask(
    "src/domain/author-search.ts",
    [
      { query: "stephen", limit: 12 },
      { query: "stephen", limit: 3 },
      { query: "zz", limit: 12 },
    ].map((q) => ({ ...q, shelf: SHELF, catalog: CATALOG })),
    ({ query, shelf, catalog, limit }) => mergeAuthors(libraryAuthors(query, shelf), catalog, limit).map((a) => ({ ...a, line: authorLine(a) })),
  ),
  "author-books": ask("src/domain/author-search.ts", ["charlotte bronte", "Peter Straub", "…", "Nobody"].map((name) => ({ name, shelf: SHELF })), ({ name, shelf }) => booksByAuthor(shelf, name).map((e) => e.id)),
  "author-id": ask("src/domain/author-search.ts", ["OL23919A", "OL23919W", "ol23919a", "OL1A/../x", ""], isOpenLibraryAuthorKey),

  "top-results": ask(
    "src/domain/top-results.ts",
    [
      [],
      [top("book")],
      [
        top("book", ["Dune Messiah", 3], ["Dune: House Atreides", 3], ["The Road to Dune", 2]),
        top("series", ["Dune (series)", 4], ["Legends of Dune", 2]),
        top("library", ["Dune", 4, true], ["Children of Dune", 2, true]),
        top("author", ["Frank Herbert", 2]),
      ],
      [top("library", ["Misery", 1, true]), top("book", ["The Stand", 1], ["It", 1]), top("author", ["Stephen King", 4])],
      [top("series", ["Import Tuners", 3]), top("place", ["Import from Goodreads and more", 3, true])],
      TOP_KINDS.map((kind) => top(kind, ...Array.from({ length: 10 }, (_, i): [string, number] => [`${kind} ${i}`, i === 3 ? 4 : 1 + (i % 2)]))),
      TOP_KINDS.map((kind) => top(kind, [kind, 2])).reverse(),
    ],
    topResults,
  ),
  "top-found": ask(
    "src/domain/top-results.ts",
    [
      { query: "dune", title: "Dune", others: [] },
      { query: "9780441013593", title: "Dune", others: [] },
      { query: "herbert", title: "Dune", others: ["Frank Herbert", null] },
    ],
    ({ query, title, others }) => foundScore(query, title, others),
  ),
  "top-author-score": ask(
    "src/domain/top-results.ts",
    [
      ["tolkien", "J.R.R. Tolkien", 90_000, 0],
      ["le guin", "Ursula K. Le Guin", 20_000, 0],
      ["stephen king", "Stephen King", 90_000, 0],
      ["step", "Stephen King", 90_000, 0],
      ["king", "Stephen King", undefined, 0],
      ["king", "Stephen King", undefined, 2],
      ["dune", "J. Dune", 12, 0],
      ["dune", "J. Dune", 499, 1],
      ["dune", "J. Dune", 500, 0],
      ["jane dune", "Jane Dune", 12, 0],
      ["zz", "Jane Dune", 9000, 0],
    ].map(([query, name, reads, libraryCount]) => ({ query, author: { ...author(name as string, { reads: reads as number | undefined }), libraryCount } }) as { query: string; author: Author & { libraryCount: number } }),
    ({ query, author }) => authorScore(query, author),
  ),
  "top-writer": ask(
    "src/domain/top-results.ts",
    [
      { authors: [], titles: [{ score: 3, author: "Brian Herbert" }, { score: 4, author: " Frank Herbert " }, { score: 4, author: "Somebody Else" }] },
      { authors: [named("J. Dune", 1), named("frank herbert", 1, true)], titles: [{ score: 4, author: "Frank Herbert" }] },
      { authors: [named("Stephen King", 3)], titles: [{ score: 4, author: "Frank Herbert" }] },
      { authors: [named("J. Dune", 1)], titles: [{ score: 2, author: "Frank Herbert" }, { score: 4, author: null }, { score: 4, author: "  " }] },
    ],
    ({ authors, titles }) => withAuthorOfTop(authors, authorOfTop(authors, titles), (name) => ({ name })).map((a) => ({ name: a.item.name, score: a.score, own: a.own ?? false })),
  ),
  "series-rank": ask(
    "src/domain/series-search.ts",
    [["dune", 8], ["dune", 2], ["legends", 8], ["herbert", 8], ["zzz", 8], ["", 8]].map(([query, limit]) => ({ query: query as string, limit: limit as number, series: SERIES_FOUND })),
    ({ query, limit, series }) => rankSeries(query, series, limit),
  ),
  "series-library": ask(
    "src/domain/series-search.ts",
    ["dune", "tower", "king", "emma", "du", "alone", ""].map((query) => ({ query, shelf: SERIES_SHELF })),
    ({ query, shelf }) => librarySeries(query, shelf),
  ),
  "series-merge": ask(
    "src/domain/series-search.ts",
    [["dune", 12], ["dune", 2], ["tower", 12], ["zzz", 12]].map(([query, limit]) => ({ query: query as string, limit: limit as number, shelf: SERIES_SHELF, catalog: SERIES_FOUND })),
    ({ query, limit, shelf, catalog }) => mergeSeries(librarySeries(query, shelf), catalog, limit).map((s) => ({ ...s, line: seriesLine(s) })),
  ),
  "series-space": ask("src/domain/series-search.ts", SERIES_PAGES, ({ name, author, shelf, found }) => {
    const space = seriesSpace(name, author, shelf, found);
    return { tiles: space.tiles, mine: space.mine, missing: space.missing.map((t) => t.key), titles: space.tiles.map(numberedTitle), count: seriesCountLine(space) };
  }),
  "series-add-rest": ask(
    "src/domain/series-search.ts",
    [0, 1, 2].flatMap((mine) => [0, 1, 2, 60].map((missing) => ({ mine, missing }))),
    ({ mine, missing }) => addRestLabel({ mine, missing: Array.from({ length: missing }) as never }),
  ),

  "shelve-notice": ask(
    "src/domain/shelve.ts",
    [null, ...STATUSES].flatMap((was) => STATUSES.map((now) => ({ was, now }))),
    ({ was, now }) => shelveNotice(was, now),
  ),

  "author-space": ask("src/domain/author-page.ts", SPACES, spaceOf),
  "author-sorts": ask(
    "src/domain/author-page.ts",
    AUTHOR_SORTS.map((s) => ({ sort: s.key, label: s.label, tiles: spaceOf(SPACES[1]).standalone.concat(spaceOf(SPACES[2]).standalone) })),
    ({ sort, tiles }) => sortTiles(tiles, sort).map((t) => t.title),
  ),
  "author-series-lines": ask("src/domain/author-page.ts", SPACES, (q) => {
    const space = spaceOf(q);
    return {
      places: space.series.map(placeInSeries),
      labels: space.series.map((s) => s.tiles.map(seriesTileLabel)),
      spoken: [...space.series.flatMap((s) => s.tiles), ...space.standalone].map((t) => tileSpoken(t, LIBRARY_STATUS_LABELS)),
      next: space.upNext && upNextLine(space.upNext),
    };
  }),
  "author-life": ask("src/domain/author-page.ts", ["1947–", "1835–1910", " 1947 – ", "", null], (years) => authorLife(years)),

  "comic-labels": ask(
    "src/domain/comics.ts",
    KINDS.flatMap((kind) => ["12", "#1/2", null, " "].map((number) => ({ kind, number }))),
    ({ kind, number }) => comicLabel(kind, number),
  ),
  "comic-series": ask(
    "src/domain/comics.ts",
    [run({}), run({ yearEnd: 2012, issueCount: 1 }), run({ kind: "collected", yearEnd: 2019, issueCount: 1200 }), run({ publisher: null, yearBegan: null, issueCount: null }), run({ name: "(2012)", issueCount: 0 })],
    (s) => ({ title: seriesTitle(s.name), line: comicSeriesLine(s) }),
  ),
  "comic-added": ask(
    "src/domain/comics.ts",
    SERIES_ADD_STATUSES.flatMap((status) => (["issue", "collected"] as const).flatMap((kind) => [0, 1, 5].map((added) => ({ added, status, kind })))),
    ({ added, status, kind }) => seriesAddedMessage(added, status, kind),
  ),
  "comic-through": ask(
    "src/domain/comics.ts",
    [0, 1, 1.5, 3].map((through) => ({ through, issues: [issue("1", 1), issue("1.5", 1.5), issue("2", 2), issue("3", 3), issue("Annual 1", null)] })),
    ({ issues, through }) => issuesThrough(issues, through).map((i) => i.number),
  ),

  "pick-vote": ask(
    "src/domain/pick-vote.ts",
    VOTES.flatMap((counts) => [true, false].map((closed) => ({ closed, votes: counts }))),
    ({ closed, votes: counts }) => ({
      result: pickVoteResult({ closed, books: votes(counts) }),
      leaders: pickVoteLeaders(votes(counts)).map((b) => b.title),
      shows: showsCounts({ books: votes(counts) }),
      labels: counts.map((n) => votesLabel(n ?? 0)),
    }),
  ),
  "pick-vote-time": ask(
    "src/domain/pick-vote.ts",
    [71.9, 24, 23.6, 23, 1.4, 1, 0.5, 0, -3, 168].map((hours) => ({ now: NOW, closesAt: new Date(Date.parse(NOW) + hours * 3_600_000).toISOString() })),
    ({ now, closesAt }) => pickVoteTimeLeft(closesAt, new Date(now)),
  ),
  "pick-vote-words": ask("src/domain/pick-vote.ts", ["k7mq2xwp"], (code) => ({
    title: PICK_VOTE_TITLE,
    invite: PICK_VOTE_INVITE,
    note: PICK_VOTE_NOTE,
    min: PICK_VOTE_MIN,
    max: PICK_VOTE_MAX,
    lengths: PICK_VOTE_LENGTHS,
    hours: PICK_VOTE_DEFAULT_HOURS,
    address: pickVoteAddress(code),
  })),
  "pick-vote-problems": ask(
    "src/domain/pick-vote.ts",
    ["needs_two_to_four", "not_your_book", "already_open", "rate_limit", "not_found", "is_yours", "closed", "no_such_book", "full"].map((code) => `ERROR: pick_vote_${code}`),
    pickVoteProblem,
  ),

  "discover-lengths": ask("src/domain/discovery.ts", [0], () => Object.entries(LENGTHS).map(([key, { label, note }]) => ({ key, label, note }))),
  "discover-dismissed": ask(
    "src/domain/discovery.ts",
    [
      { later: true, reason: null, pages: 480, author: "Bram Stoker" },
      { later: false, reason: null, pages: 480, author: "Bram Stoker" },
      { later: false, reason: "genre" as const, pages: 480, author: "Bram Stoker" },
      { later: false, reason: "length" as const, pages: 480, author: "Bram Stoker" },
      { later: false, reason: "length" as const, pages: null, author: null },
      { later: false, reason: "author" as const, pages: 480, author: "Bram Stoker" },
      { later: false, reason: "author" as const, pages: null, author: null },
    ],
    dismissedNote,
  ),

  "award-read": ask(
    "src/domain/awards.ts",
    [
      { read: 12, total: 98 },
      { read: 1, total: 1 },
      { read: 0, total: 1200 },
    ],
    readLine,
  ),

  "get-a-copy": ask(
    "src/domain/get-a-copy.ts",
    [
      { title: "Pride and Prejudice", authors: ["Jane Austen"], sources: { ...NO_SOURCES, gutenbergId: "1342", standardEbooksId: "jane-austen/pride-and-prejudice", librivoxId: "253", appleBooksId: "395545366" } },
      { title: "The Way of Kings", authors: ["Brandon Sanderson"], sources: { ...NO_SOURCES, publishers: ["Tor Books"] } },
      { title: "Piranesi", authors: ["Susanna Clarke"], sources: NO_SOURCES },
    ],
    ({ title, authors, sources }) => getACopy({ title, authors }, sources),
  ),

  /** As the Android app asks for it on a phone set to the US. */
  "print-book": ask(
    "src/domain/get-a-copy.ts",
    [
      { title: "Pride and Prejudice", authors: ["Jane Austen"], sources: { ...NO_SOURCES, gutenbergId: "1342", standardEbooksId: "jane-austen/pride-and-prejudice", librivoxId: "253" }, printIsbn: "9780141439518", code: null },
      { title: "Piranesi", authors: ["Susanna Clarke"], sources: NO_SOURCES, printIsbn: "9781635577808", code: "1234" },
      { title: "Piranesi", authors: ["Susanna Clarke"], sources: NO_SOURCES, printIsbn: null, code: null },
    ],
    ({ title, authors, sources, printIsbn, code }) => getACopy({ title, authors }, sources, { ids: { ...NO_REFERRALS, bookshop: code }, surface: "app_us" }, { printIsbn }),
  ),

  /** Which of a friend's books get "Give to …". */
  "can-give": ask("src/domain/give-a-book.ts", [
    { status: "want_to_read", comicKind: null },
    { status: "want_to_read", comicKind: "manga" },
    ...["reading", "finished", "did_not_finish"].map((status) => ({ status, comicKind: null })),
  ], ({ status, comicKind }) => canGive({ status, book: { comic_kind: comicKind } })),

  "print-gift": ask("src/domain/give-a-book.ts", [
    { isbn13: "9781635577808", code: null },
    { isbn13: "9781635577808", code: "1234" },
    { isbn13: null, code: null },
  ], ({ isbn13, code }) => printGift(isbn13, "Priya", { ids: { ...NO_REFERRALS, bookshop: code }, surface: "app_us" })),
};

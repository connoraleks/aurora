import { SPINE_SAMPLE, SPINE_SAMPLE_SERIES } from "../app/design/spines/sample";
import { seriesKey } from "./discovery";
import { GENRES } from "./genres";
import { seriesGenres } from "./series-shelf";
import { ask, type SharedCases } from "./shared-cases-ask";
import { fallbackPalette, parsePalette, spineLayout, spinePages, spinePaint, type SpinePalette } from "./spines";

// How the Library's shelves look (shared-cases.ts says what these are for).

interface SpineBook {
  title: string;
  author: string | null;
  pages: number;
  genre: string | null;
  series: string | null;
}

const spine = (title: string, more: Partial<SpineBook> = {}): SpineBook => ({ title, author: null, pages: 320, genre: null, series: null, ...more });

/** Each binding, thin and thick, with an author and without, one word and many. */
const ALL_SORTS: SpineBook[] = GENRES.flatMap(({ slug }, i) => [
  spine("Emma", { genre: slug, pages: 60 + i * 30, author: "Jane Austen" }),
  spine("The Curious Incident of the Dog in the Night-Time", { genre: slug, pages: 900 - i * 20, author: "Mark Haddon" }),
  spine("A Second of Its Kind", { genre: slug, pages: 260, author: "Jordan Abernathy-Whitcombe", series: `series ${i}` }),
]);

const ODD_SPINES: SpineBook[] = [
  spine(""),
  spine("   "),
  spine("It"),
  spine("Sapiens: A Brief History of Humankind and Everything It Built Along the Way", { pages: 100 }),
  spine("Mistborn: The Final Empire (Mistborn, #1)", { pages: 90, author: "Brandon Sanderson" }),
  spine(": all of it is a subtitle", { pages: 80 }),
  spine("Donaudampfschifffahrtselektrizitätenhauptbetriebswerkbauunterbeamtengesellschaft", { pages: 200 }),
  spine("Les Misérables", { author: "Victor Hugo", genre: "classics", pages: 1232 }),
  spine("Straße der Ölsardinen", { author: "John Steinbeck", genre: "fantasy" }),
  spine("三体", { author: "刘慈欣", genre: "science-fiction", pages: 472 }),
  spine("موسم الهجرة إلى الشمال", { author: "الطيب صالح" }),
  spine("🐛 Worms 🐛", { author: "🐛", genre: "children", pages: 5000 }),
  spine("Harry Potter and the Philosopher’s\u00a0Stone", { author: "J.K.Rowling" }),
  spine("A title that goes on, and on, and on, until nobody who picks it up remembers how it ever began or why", { pages: 1 }),
];

const palette = (base: string, accent: string, ink: string): SpinePalette => ({ base, accent, ink });

const ODD_PALETTES = [
  palette("#000000", "#ff00ff", "#ff00ff"),
  palette("#000000", "#ffffff", "#ffffff"),
  palette("#ffffff", "#000000", "#000000"),
  palette("#808080", "#7f7f7f", "#1b1a1f"),
  palette("#00ff00", "#ff0000", "#1b1a1f"),
  palette("#0000ff", "#ffff00", "#ffff00"),
  palette("#777777", "#787878", "#f4ebdd"),
  palette("#202020", "#303030", "#f4ebdd"),
];

const GENRE_BOOKS: { series: string | null; genre: string | null }[][] = [
  [],
  [{ series: "Dune", genre: null }],
  [{ series: null, genre: "fantasy" }],
  [
    { series: "Dune", genre: "science-fiction" },
    { series: "The Dune Series", genre: "fantasy" },
    { series: "Dune", genre: "fantasy" },
    { series: "Discworld", genre: "humor" },
  ],
  [
    { series: "Dune", genre: "science-fiction" },
    { series: "Dune", genre: "adventure" },
  ],
];

export const LOOK_CASES: Record<string, SharedCases> = {
  "spine-layouts": ask(
    "src/domain/spines.ts",
    [
      ...SPINE_SAMPLE.map(([, , title, author, pages, genre]) => spine(title, { author, pages, genre, series: SPINE_SAMPLE_SERIES[title] ? seriesKey(SPINE_SAMPLE_SERIES[title][0]) : null })),
      ...ALL_SORTS,
      ...ODD_SPINES,
    ],
    spineLayout,
  ),
  "spine-pages": ask(
    "src/domain/spines.ts",
    [
      { copy: 500, book: 300 },
      { copy: null, book: 300 },
      { copy: 0, book: null },
      { copy: -4, book: 12 },
      { copy: 90000, book: null },
      { copy: null, book: null },
    ],
    ({ copy, book }) => spinePages(copy, book),
  ),
  "spine-paints": ask("src/domain/spines.ts", [...SPINE_SAMPLE.map(([, , , , , , base, accent, ink]) => palette(base, accent, ink)), ...ODD_PALETTES], spinePaint),
  "spine-cloths": ask("src/domain/spines.ts", ["", ...SPINE_SAMPLE.map(([, , title]) => title)], fallbackPalette),
  "spine-palettes": ask(
    "src/domain/spines.ts",
    [palette("#040603", "#26F307", "#26F307"), palette("#444444", "#ffffff", "#555555"), palette("red", "#ffffff", "#ffffff"), palette("#fff", "#000000", "#000000"), { base: "#000000", accent: null, ink: "#ffffff" }],
    parsePalette,
  ),
  "series-genres": ask("src/domain/series-shelf.ts", GENRE_BOOKS, (books) => {
    const entries = books.map(({ series, genre }) => ({ status: "finished", updated_at: "", book: { title: "A book", series_name: series }, genre }));
    return Object.fromEntries(seriesGenres(entries, (entry) => entry.genre));
  }),
};

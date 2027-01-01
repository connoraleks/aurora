import { SPINE_SAMPLE, SPINE_SAMPLE_SERIES } from "../app/design/spines/sample";
import { seriesKey } from "./discovery";
import { GENRES } from "./genres";
import { seriesGenres } from "./series-shelf";
import { ask, type SharedCases } from "./shared-cases-ask";
import { bookShelfLabel, missingShelfLabel, stackRating, stackShelfLabel, type ShelfLabel } from "./shelf-label";
import { parseShelfLook, SHELF_BACK_LABELS, SHELF_BACK_WOOD, SHELF_BACKS, SHELF_EDGE_LABELS, SHELF_EDGES, SHELF_LABEL_COLORS, SHELF_LABELS, SHELF_MATERIALS, SHELF_STYLES } from "./shelf-look";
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

/** "rgba(255, 255, 255, 0.55)" and "#ffffff" as a color and how much of it shows. */
function tint(css: string): { color: string; alpha: number } {
  const [r, g, b, alpha] = (css.match(/^rgba\((.*)\)$/)?.[1] ?? "").split(",").map(Number);
  return alpha === undefined ? { color: css, alpha: 1 } : { color: `#${[r, g, b].map((v) => v.toString(16).padStart(2, "0")).join("")}`, alpha };
}

const tints = (colors: object) => Object.fromEntries(Object.entries(colors).map(([name, css]) => [name, tint(css as string)]));

export const labelWords = ({ number, title, second, end }: ShelfLabel) => ({
  number,
  title,
  stars: second.kind === "stars" ? second.rating : null,
  percent: second.kind === "progress" ? second.percent : null,
  text: second.kind === "text" ? second.text : null,
  end: end ?? null,
});

const LABELLED = [
  { title: "Dune", author: "Frank Herbert", status: "reading", percent: 41.2, rating: 7, number: 1, year: null },
  { title: "Dune", author: "Frank Herbert", status: "finished", percent: 100, rating: 9, number: 2.5, year: "2025" },
  { title: "Dune", author: null, status: "finished", percent: 100, rating: null, number: null, year: null },
  { title: "Dune", author: "Frank Herbert", status: "want_to_read", percent: 0, rating: null, number: 0, year: null },
];

export const LOOK_CASES: Record<string, SharedCases> = {
  "shelf-styles": ask("src/domain/shelf-look.ts", SHELF_STYLES, (style) => ({
    label: SHELF_LABELS[style],
    board: style === "none" ? null : tints(SHELF_MATERIALS[style]),
    labels: style === "none" ? null : tints(SHELF_LABEL_COLORS[style]),
    wood: style === "none" ? null : SHELF_BACK_WOOD[style],
  })),
  "shelf-choices": ask("src/domain/shelf-look.ts", ["backs", "edges"], (of) =>
    of === "backs" ? SHELF_BACKS.map((back) => [back, SHELF_BACK_LABELS[back]]) : SHELF_EDGES.map((edge) => [edge, SHELF_EDGE_LABELS[edge]]),
  ),
  "shelf-look-rows": ask(
    "src/domain/shelf-look.ts",
    [
      { bookcase_shelf: "oak", bookcase_back: "wood", bookcase_edge: "thin" },
      { bookcase_shelf: "glass", bookcase_back: "none", bookcase_edge: "names" },
      { bookcase_shelf: "none", bookcase_back: "color", bookcase_edge: "labels" },
      { bookcase_shelf: "marble", bookcase_back: "fog", bookcase_edge: "gilded" },
      { bookcase_shelf: null, bookcase_back: null, bookcase_edge: null },
    ],
    (row) => {
      const { shelf, back, edge } = parseShelfLook(row);
      return { shelf, back, edge };
    },
  ),
  "shelf-label-books": ask("src/domain/shelf-label.ts", LABELLED, (book) => labelWords(bookShelfLabel(book))),
  "shelf-label-stacks": ask(
    "src/domain/shelf-label.ts",
    [
      { name: "Rainy days", count: 1, years: null },
      { name: "Rainy days", count: 12, years: "2024–26" },
    ],
    ({ name, count, years }) => labelWords(stackShelfLabel(name, count, years)),
  ),
  "shelf-label-missing": ask(
    "src/domain/shelf-label.ts",
    [
      { title: "Dune Messiah", number: 2 },
      { title: "Dune Messiah", number: null },
    ],
    ({ title, number }) => labelWords(missingShelfLabel(title, number)),
  ),
  "shelf-ratings": ask("src/domain/shelf-label.ts", [[], [null], [7], [7, 8], [null, 9, 10, 4], [1, 2, 2]], stackRating),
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

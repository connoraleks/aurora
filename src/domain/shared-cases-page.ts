import { cleanNames, PANELS, PROMPTS, resolvePanels, reviewExcerpt, visiblePanels } from "./profile-showcase";
import { backdropBooks, parseSpace, statusAge, type SpaceBook } from "./profile-space";
import { ask, type SharedCases } from "./shared-cases-ask";

// What somebody put on their page: its panels, their status, theme, Top 8, favorites and answers,
// read from what the database sends (shared-cases.ts says what these are for).

const spaceBook = (b: SpaceBook) => ({ id: b.id, title: b.title, authors: b.authors, coverUrl: b.cover_url });

const DUNE = { id: "dune", title: "Dune", authors: ["Frank Herbert"], cover_url: "https://covers.example/dune.jpg" };
const EMMA = { id: "emma", title: "Emma", authors: ["Jane Austen"], cover_url: null };
const PAIR = { id: "omens", title: "Good Omens", authors: ["Terry Pratchett", "Neil Gaiman"], cover_url: "https://covers.example/omens.jpg" };

const FULL = {
  status: { text: "Ch. 32, do not talk to me", set_at: "2026-12-28T09:00:00+00:00", pinned: false },
  theme: { backdrop: "night", accent: "custom", font: "mono", accent_color: "#5B8DEF", backdrop_color: null, card_style: "accent", card_color: null },
  shows_books: true,
  top_books: [DUNE, EMMA],
  theme_book: { ...PAIR, note: "The end of the world, and funny" },
  panels: { order: ["bookcase", "top_books"], hidden: ["portrait"] },
  favorites: { authors: ["Jane Austen", " jane  austen "], series: ["Dune"] },
  prompts: [{ key: "gift", answer: " Good  Omens " }],
  featured_review: { ...DUNE, rating: 9, review: "Slow, then all at once.", has_spoilers: true },
  featured_shelf: { id: "beach", name: "Beach", description: "Sand in the pages", count: 14, books: [EMMA, DUNE] },
};

const SPACES: unknown[] = [
  null,
  {},
  FULL,
  // For somebody who may not see their books.
  { ...FULL, shows_books: false, top_books: [], theme_book: null, featured_review: null, featured_shelf: null },
  { ...FULL, status: { text: "Pinned to the mast", set_at: "2025-01-01T00:00:00+00:00", pinned: true } },
  // Nothing in here is what it should be.
  {
    status: "reading", theme: "dark", shows_books: "yes", top_books: { 0: DUNE }, theme_book: 7, panels: [], favorites: ["Jane Austen"],
    prompts: { key: "gift", answer: "Emma" }, featured_review: [], featured_shelf: "beach",
  },
  { status: { text: 3 }, theme: null, top_books: [null, "Dune", { id: "dune" }, { id: 1, title: "Dune" }, { ...DUNE, authors: null, cover_url: 5 }, { ...EMMA, authors: ["Jane Austen", 4] }], theme_book: { ...EMMA, note: "" }, panels: null },
  { theme: { backdrop: "custom", accent: "custom", card_style: "custom" }, theme_book: { ...EMMA, note: 5 } },
  { theme: { backdrop: "custom", backdrop_color: "2F6F73", accent: "teal", font: "comic", card_style: "custom", card_color: "#zzzzzz" } },
  { panels: { order: ["reading", "horoscope", "reading", 4], hidden: ["horoscope", "quotes", "quotes"] } },
  { favorites: { authors: ["", "  ", "A", "B", "C", "D", "E", "F", 3], series: "Dune" } },
  {
    prompts: [
      { key: "gift", answer: "Emma" }, { key: "gift", answer: "Dune" }, { key: "zodiac", answer: "Leo" }, { key: "snack", answer: "   " }, null,
      { key: "where", answer: "In  the\nbath" }, { key: "next", answer: "x".repeat(200) }, { key: "cried", answer: "One too many" },
    ],
  },
  { featured_review: { ...DUNE, rating: null, review: "No stars given." } },
  { featured_review: { ...DUNE, rating: 8, review: "   " } },
  { featured_shelf: { id: "beach", name: "Beach", description: "", count: 1, books: [EMMA, null, DUNE] } },
  { featured_shelf: { id: "beach", name: "Beach", count: 0, books: null } },
];

function space(raw: unknown) {
  const s = parseSpace(raw);
  return {
    status: s.status && { text: s.status.text, setAt: s.status.set_at, pinned: s.status.pinned },
    theme: s.theme,
    showsBooks: s.shows_books,
    topBooks: s.top_books.map(spaceBook),
    themeBook: s.theme_book && { book: spaceBook(s.theme_book), note: s.theme_book.note },
    panels: s.panels,
    favorites: s.favorites,
    prompts: s.prompts.map((p) => ({ prompt: p.key, answer: p.answer })),
    review: s.featured_review && { book: spaceBook(s.featured_review), rating: s.featured_review.rating, review: s.featured_review.review, spoilers: s.featured_review.has_spoilers },
    shelf: s.featured_shelf && { ...s.featured_shelf, books: s.featured_shelf.books.map(spaceBook) },
  };
}

const NOW = "2026-12-31T12:00:00Z";

const LONG = "word ".repeat(150);

export const PAGE_CASES: Record<string, SharedCases> = {
  "page-space": ask("src/domain/profile-space.ts", SPACES, space),
  "page-panels": ask(
    "src/domain/profile-showcase.ts",
    [
      { order: [], hidden: [] },
      { order: ["guestbook", "theme_book"], hidden: ["reading"] },
      { order: ["quotes"], hidden: ["quotes"] },
      { order: ["reading", "horoscope", "reading"], hidden: ["horoscope"] },
      { order: [...PANELS].reverse(), hidden: [...PANELS] },
      { order: ["achievements", "review", "bookcase"], hidden: ["shelf", "portrait"] },
    ],
    ({ order, hidden }) => {
      const panels = resolvePanels(order, hidden);
      return { order: panels.order, visible: visiblePanels(panels) };
    },
  ),
  "page-prompts": ask("src/domain/profile-showcase.ts", ["prompts"], () => PROMPTS.map(({ key, label }) => ({ key, label }))),
  /** The books it glows with. */
  "page-glow": ask(
    "src/domain/profile-space.ts",
    [FULL, { ...FULL, theme: { backdrop: "glow" } }, { ...FULL, theme_book: null }, { ...FULL, theme_book: { ...EMMA, note: null } }, { ...FULL, theme_book: null, top_books: [] }],
    (raw) => backdropBooks(parseSpace(raw)).map((b) => b.id),
  ),
  "status-age": ask(
    "src/domain/profile-space.ts",
    [
      { setAt: "2026-12-31T11:59:00Z", pinned: false },
      { setAt: "2026-12-30T12:00:01+00:00", pinned: false },
      { setAt: "2026-12-30T12:00:00+00:00", pinned: false },
      { setAt: "2026-12-29T12:00:01.25+00:00", pinned: false },
      { setAt: "2026-12-26T08:00:00+00:00", pinned: false },
      { setAt: "2026-12-31T13:00:00Z", pinned: false },
      { setAt: "", pinned: false },
      { setAt: "", pinned: true },
    ],
    ({ setAt, pinned }) => statusAge({ set_at: setAt, pinned }, new Date(NOW)),
  ),
  "clean-names": ask(
    "src/domain/profile-showcase.ts",
    [[], ["Jane Austen", "JANE AUSTEN", "  Jane\u00a0 Austen "], ["", " "], ["A", "B", "C", "D", "E", "F"], ["x".repeat(80), "x".repeat(60)], [`${"y".repeat(59)} z`]],
    (names) => cleanNames(names),
  ),
  "review-excerpt": ask("src/domain/profile-showcase.ts", ["Short.", "  Trimmed.  ", LONG, "x".repeat(700), `${"x".repeat(300)} ${"y".repeat(400)}`, "z".repeat(600)], (review) => reviewExcerpt(review)),
};

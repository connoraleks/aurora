import { bannerBooks, favoriteStacks, type ShelvedBook } from "./favorite-books";
import { cleanNames, PANELS, PROMPTS, resolvePanels, reviewExcerpt, visiblePanels } from "./profile-showcase";
import { backdropBooks, GUESTBOOK_MAX, guestbookError, guestbookTitle, parseSpace, statusAge, type SpaceBook } from "./profile-space";
import { finishedHeading, parsePublicPage } from "./public-page";
import { withTitleSeries } from "./series-shelf";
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

/** A copy on somebody's shelf: its book's id is its title. */
interface Shelved {
  title: string;
  author: string;
  status: string;
  rating: number | null;
  touched: string;
  cover: boolean;
  series: string | null;
  position: number | null;
}

const on = (title: string, over: Partial<Shelved> = {}): Shelved => ({
  title, author: "Stephen King", status: "finished", rating: null, touched: "2026-12-01T00:00:00Z", cover: true, series: null, position: null, ...over,
});

const shelved = (shelf: readonly Shelved[]): ShelvedBook[] =>
  withTitleSeries(
    shelf.map((s) => ({
      id: `copy-${s.title}`,
      status: s.status,
      rating: s.rating,
      updated_at: s.touched,
      book: { id: s.title, title: s.title, authors: [s.author], cover_url: s.cover ? `https://covers.example/${s.title}` : null, series_name: s.series, series_position: s.position },
    })),
  );

const KING = [
  on("Cell", { rating: 4 }),
  on("It", { rating: 10 }),
  on("Holly", { status: "want_to_read" }),
  on("Misery", { status: "reading" }),
  on("Carrie", { rating: 8 }),
  on("Cujo", { status: "did_not_finish", rating: 9 }),
  on("Dune", { author: "Frank Herbert", rating: 10 }),
];
const UNREAD = [on("It", { cover: false, status: "want_to_read" }), on("Cujo", { status: "want_to_read" })];
const ALIKE = [on("Rose", { touched: "2026-12-02T00:00:00Z" }), on("Joyland"), on("Insomnia"), on("Desperation", { touched: "2026-11-01T00:00:00Z" })];
const THREE_BODY = [
  on("Death's End", { author: "Cixin Liu", series: "The Three-Body Problem", position: 3, status: "want_to_read" }),
  on("The Dark Forest", { author: "Cixin Liu", series: "The Three-Body Problem", position: 2 }),
  on("The Three-Body Problem", { author: "Cixin Liu", series: "Remembrance of Earth's Past", position: 1, cover: false }),
  on("The Redemption of Time", { author: "Baoshu", series: "Remembrance of Earth's Past", position: 4 }),
];
const MANY = Array.from({ length: 15 }, (_, i) => on(`Book ${String(i + 1).padStart(2, "0")}`, { rating: 10 - (i % 5) }));

const AUTHORS = { authors: ["stephen king", "Ursula K. Le Guin"], series: [] };
const BODY = { authors: [], series: ["Three-Body Problem", "Remembrance of Earth's Past", "Earthsea", "The"] };
const NOBODY = { authors: [], series: [] };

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
  /** Its title, how long a note may be, and what the database says against one. */
  guestbook: ask(
    "src/domain/profile-space.ts",
    [
      { first: "Ana", yours: false, said: "" },
      { first: "James", yours: false, said: "guestbook_rate_limit" },
      { first: "Ana", yours: true, said: 'new row violates row-level security policy for table "guestbook_entries"' },
    ],
    ({ first, yours, said }) => ({ most: GUESTBOOK_MAX, title: guestbookTitle(first, yours), error: guestbookError(said) }),
  ),
  /** The books behind each favorite, best first; the ones with none are names. */
  "favorite-stacks": ask(
    "src/domain/favorite-books.ts",
    [
      { favorites: AUTHORS, shelf: KING },
      { favorites: AUTHORS, shelf: UNREAD },
      { favorites: AUTHORS, shelf: UNREAD.slice(1) },
      { favorites: AUTHORS, shelf: ALIKE },
      { favorites: BODY, shelf: THREE_BODY },
      { favorites: { authors: ["Cixin Liu"], series: ["The Three-Body Problem Series"] }, shelf: THREE_BODY },
      { favorites: { authors: ["!"], series: ["!"] }, shelf: KING },
      { favorites: BODY, shelf: [] },
    ],
    ({ favorites, shelf }) => {
      const stacks = favoriteStacks(favorites, shelved(shelf));
      const stack = (s: { name: string; books: SpaceBook[]; detail: string; key?: string }) => ({ name: s.name, books: s.books.map((b) => b.id), detail: s.detail, key: s.key ?? null });
      return { authors: stacks.authors.map(stack), series: stacks.series.map(stack), otherAuthors: stacks.otherAuthors, otherSeries: stacks.otherSeries };
    },
  ),
  /** The covers behind a name. */
  "favorite-banner": ask(
    "src/domain/favorite-books.ts",
    [
      { top: [], favorites: NOBODY, shelf: MANY },
      { top: [], favorites: NOBODY, shelf: MANY.slice(0, 5) },
      { top: [], favorites: NOBODY, shelf: MANY.slice(0, 4) },
      { top: ["Book 09", "Book 02"], favorites: NOBODY, shelf: MANY },
      { top: ["Dune"], favorites: { authors: ["Stephen King"], series: ["The Three-Body Problem"] }, shelf: [...THREE_BODY, ...KING] },
      { top: ["Dune"], favorites: { authors: ["Baoshu", "Cixin Liu"], series: [] }, shelf: [...KING, ...THREE_BODY] },
      { top: ["A", "B", "C", "D", "E"], favorites: AUTHORS, shelf: [] },
      { top: [], favorites: AUTHORS, shelf: [...UNREAD, ...KING.slice(0, 3)] },
    ],
    ({ top, favorites, shelf }) => bannerBooks(top.map((id) => ({ id, title: id, authors: [], cover_url: `https://covers.example/${id}` })), favorites, shelved(shelf)).map((b) => b.id),
  ),
  /** What anybody may open when a library isn't shared with them. */
  "public-page": ask(
    "src/domain/public-page.ts",
    [
      null,
      {},
      { username: "ana" },
      { username: "ana", name: "Ana Reyes" },
      {
        username: "ana", name: "Ana Reyes", books: 12, top_books: [DUNE, null], reading: [{ ...EMMA, percent: 41.8 }, { ...PAIR, percent: 130 }, { ...DUNE, percent: null }],
        finished: [{ ...DUNE, rating: 9 }, { ...EMMA, rating: null }, { title: "No id", rating: 3 }], dates_hidden: false,
      },
      { username: "ana", name: "Ana Reyes", books: -1, top_books: "Dune", reading: {}, finished: [{ ...PAIR, rating: 0 }], dates_hidden: true },
    ],
    (raw) => {
      const page = parsePublicPage(raw);
      return (
        page && {
          name: page.name,
          topBooks: page.space.top_books.map(spaceBook),
          reading: page.reading.map((b) => ({ book: spaceBook(b), percent: b.percent })),
          finished: page.finished.map((b) => ({ book: spaceBook(b), rating: b.rating })),
          heading: finishedHeading(page),
        }
      );
    },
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

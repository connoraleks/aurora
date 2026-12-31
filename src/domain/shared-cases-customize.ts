import { changeProfileBookcase, DEFAULT_PROFILE_BOOKCASE, parseProfileBookcaseForm, pinChoices, togglePin, type ProfileBookcase } from "./profile-bookcase";
import { FAVORITES_MAX, FAVORITE_NAME_MAX, PANEL_HINTS, PANEL_LABELS, PANELS, panelsToStore, parsePrompts, PROMPTS_MAX, PROMPT_ANSWER_MAX, suggestNames, type PagePanels } from "./profile-showcase";
import { cleanLine, STATUS_MAX, statusUntil, TOP_BOOKS_MAX } from "./profile-space";
import { ask, type SharedCases } from "./shared-cases-ask";

// Customizing your page: what may be saved, and how your bookcase stands for others
// (shared-cases.ts says what these are for).

const reversed = [...PANELS].reverse();
const twelve = Array.from({ length: 12 }, (_, i) => `series-${i}`);

const CHANGES: { from: Partial<ProfileBookcase>; change: Partial<ProfileBookcase> }[] = [
  { from: {}, change: { arrange: "year" } },
  { from: { arrange: "year" }, change: { showDates: false } },
  { from: { arrange: "author" }, change: { showDates: false } },
  { from: { arrange: "author", showDates: false }, change: { arrange: "year" } },
  { from: { arrange: "author", showDates: false }, change: { arrange: "genre" } },
  { from: { arrange: "status", showDates: false }, change: { showDates: true } },
  { from: { pinned: ["series-a"] }, change: { stackSeries: true } },
];

export const CUSTOMIZE_CASES: Record<string, SharedCases> = {
  "panel-words": ask("src/domain/profile-showcase.ts", ["panels"], () => PANELS.map((key) => ({ key, label: PANEL_LABELS[key], hint: PANEL_HINTS[key] }))),
  "page-limits": ask("src/domain/profile-space.ts", ["limits"], () => ({ status: STATUS_MAX, top: TOP_BOOKS_MAX, names: FAVORITES_MAX, name: FAVORITE_NAME_MAX, answers: PROMPTS_MAX, answer: PROMPT_ANSWER_MAX })),
  "panels-to-store": ask(
    "src/domain/profile-showcase.ts",
    [
      { order: [...PANELS], hidden: [] },
      { order: [...PANELS], hidden: ["guestbook", "reading"] },
      { order: reversed, hidden: [] },
      { order: reversed, hidden: ["theme_book", "guestbook"] },
    ] satisfies PagePanels[],
    (panels) => panelsToStore(panels),
  ),
  "suggest-names": ask(
    "src/domain/profile-showcase.ts",
    [
      { all: [], chosen: [] },
      { all: ["Jane Austen", "Frank Herbert", "jane  austen", "Emily Brontë"], chosen: [] },
      { all: ["Jane Austen", "Frank Herbert", "jane austen"], chosen: ["JANE AUSTEN"] },
      { all: ["", "  ", "x".repeat(61), " Ann "], chosen: [] },
      { all: ["A", "B", "C", "D", "E", "F", "G", "G"], chosen: ["C"] },
    ],
    ({ all, chosen }) => suggestNames(all, chosen, 6),
  ),
  "clean-prompts": ask(
    "src/domain/profile-showcase.ts",
    [
      [],
      [{ key: "gift", answer: "  Good \n Omens " }, { key: "snack", answer: " " }],
      [{ key: "gift", answer: "One" }, { key: "gift", answer: "Two" }, { key: "snack", answer: "Toast" }, { key: "where", answer: "Bed" }, { key: "next", answer: "Dune" }],
      [{ key: "gift", answer: `${"x".repeat(139)} y` }],
    ],
    (answers) => parsePrompts(answers),
  ),
  "clean-status": ask("src/domain/profile-space.ts", ["", "  ", " Ch. 32,\n do not  talk to me ", "x".repeat(90)], (text) => cleanLine(text, STATUS_MAX)),
  "status-until": ask(
    "src/domain/profile-space.ts",
    [null, "2026-12-28T12:00:00Z", "2026-12-20T12:00:00.5+00:00", "nonsense"],
    (setAt) => statusUntil(setAt, new Date("2026-12-31T12:00:00Z")),
  ),
  "page-bookcase-change": ask("src/domain/profile-bookcase.ts", CHANGES, ({ from, change }) => changeProfileBookcase({ ...DEFAULT_PROFILE_BOOKCASE, ...from }, change)),
  "page-bookcase-pin": ask(
    "src/domain/profile-bookcase.ts",
    [
      { pinned: [], key: "series-a", on: true, showing: ["series-a"] },
      { pinned: ["series-a", "author-b"], key: "series-a", on: false, showing: [] },
      { pinned: ["series-a", "author-b"], key: "series-a", on: true, showing: ["series-a", "author-b"] },
      { pinned: [], key: "reading", on: true, showing: ["reading"] },
      { pinned: [], key: "year-2026", on: true, showing: ["year-2026"] },
      { pinned: [], key: "author-single", on: true, showing: ["author-single"] },
      { pinned: [], key: "genre-none", on: true, showing: ["genre-none"] },
      { pinned: [], key: "genre-fantasy", on: true, showing: ["genre-fantasy"] },
      { pinned: [], key: "shelf-1", on: true, showing: ["shelf-1"] },
      { pinned: twelve, key: "author-new", on: true, showing: [...twelve, "author-new"] },
      { pinned: twelve, key: "author-new", on: true, showing: ["author-new", "series-0", "series-1"] },
    ],
    ({ pinned, key, on, showing }) => togglePin(pinned, key, on, showing),
  ),
  "page-bookcase-pins": ask(
    "src/domain/profile-bookcase.ts",
    [[], ["author-b"], ["author-gone", "author-c", "author-b"]],
    (pinned) => pinChoices(["reading", "author-a", "author-b", "author-c", "author-single"].map((key) => ({ key, title: key.toUpperCase(), entries: [] })), pinned),
  ),
  /** The pins as they're stored. */
  "page-bookcase-stored": ask("src/domain/profile-bookcase.ts", [["series-a", "", "series-a", "reading", "shelf-1"], twelve.concat("author-b")], (pinned) => {
    const row = parseProfileBookcaseForm({ arrange: "status", stackSeries: false, showDates: true, pinned });
    return "error" in row ? null : row.bookcase_pinned;
  }),
};

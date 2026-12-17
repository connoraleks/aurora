/**
 * Showcases and favorites: how you arrange your page (panel order, hidden panels), your
 * favorite authors and series, up to three questions you answer, and a featured review and
 * shelf. The database tidies and checks the same things (app.profile_pages_fill) and decides
 * who sees what (profile_space()); this holds the lists, the limits and the wording.
 * Mirrored on iPhone in ios/Aurora/Domain/ProfileShowcase.swift.
 */

import type { SpaceBook } from "./profile-space";

/** Every panel a page can show, in the order a page starts with. */
export const PANELS = [
  "theme_book",
  "top_books",
  "favorites",
  "prompts",
  "reading",
  "portrait",
  "achievements",
  "review",
  "shelf",
  "bookcase",
  "quotes",
  "guestbook",
] as const;
export type PanelKey = (typeof PANELS)[number];

export const PANEL_LABELS: Record<PanelKey, string> = {
  theme_book: "Theme book",
  top_books: "Top 8",
  favorites: "Favorites",
  prompts: "Questions",
  reading: "Reading stats",
  portrait: "Reader portrait",
  achievements: "Achievements",
  review: "Featured review",
  shelf: "Featured shelf",
  bookcase: "Bookcase",
  quotes: "Quotes",
  guestbook: "Guestbook",
};

/** One line under each panel's name in the editor. */
export const PANEL_HINTS: Record<PanelKey, string> = {
  theme_book: "The one book that sums you up",
  top_books: "Your all-time favorites, in order",
  favorites: "Authors, series and genres you love",
  prompts: "Your answers to up to three questions",
  reading: "This year, your streak and your goal",
  portrait: "What your reading says about you, written by the app",
  achievements: "Stamps you've earned, pinned ones first",
  review: "One review you're proud of",
  shelf: "One of your shelves, covers out",
  bookcase: "Everything in your library",
  quotes: "Lines you saved, pinned ones first",
  guestbook: "Notes from friends",
};

export const FAVORITES_MAX = 5;
export const FAVORITE_NAME_MAX = 60;
export const PROMPTS_MAX = 3;
export const PROMPT_ANSWER_MAX = 140;
/** How many covers a featured shelf shows on the page (the database sends this many). */
export const FEATURED_SHELF_BOOKS = 12;
/** A featured review longer than this is cut on the page, with the rest on the book's page. */
export const REVIEW_EXCERPT_MAX = 600;

/** The questions to pick from. The key is what's stored; the label is the question. */
export const PROMPTS = [
  { key: "comfort_read", label: "My comfort read" },
  { key: "gift", label: "The book I give everyone" },
  { key: "changed_me", label: "A book that changed my mind" },
  { key: "hot_take", label: "My bookish hot take" },
  { key: "underrated", label: "Most underrated book" },
  { key: "reread", label: "I could reread forever" },
  { key: "cried", label: "Last book that made me cry" },
  { key: "up_late", label: "Kept me up past midnight" },
  { key: "character", label: "A character I'd befriend" },
  { key: "where", label: "Where I read best" },
  { key: "snack", label: "My reading snack" },
  { key: "next", label: "Next on my list" },
] as const;
export type PromptKey = (typeof PROMPTS)[number]["key"];
export interface PromptAnswer {
  key: PromptKey;
  answer: string;
}

const PROMPT_KEYS = new Set<string>(PROMPTS.map((p) => p.key));
const PANEL_KEYS = new Set<string>(PANELS);

export function promptLabel(key: PromptKey): string {
  return PROMPTS.find((p) => p.key === key)?.label ?? "";
}

export interface PagePanels {
  /** Every panel, in the owner's order. */
  order: PanelKey[];
  hidden: PanelKey[];
}

export const DEFAULT_PANELS: PagePanels = { order: [...PANELS], hidden: [] };

const keys = (raw: unknown): PanelKey[] => {
  const out: PanelKey[] = [];
  for (const k of Array.isArray(raw) ? raw : []) {
    if (typeof k === "string" && PANEL_KEYS.has(k) && !out.includes(k as PanelKey)) out.push(k as PanelKey);
  }
  return out;
};

/**
 * The page's arrangement from what's stored: the owner's order, with any panel they never
 * placed (a page that was never arranged, or a panel added since) right after the panel it
 * usually follows. So a new panel lands beside its neighbor, wherever the owner moved that,
 * instead of at the bottom of every arranged page. The usual first panel has no neighbor to
 * follow and goes last, which keeps the owner's own first panel first.
 */
export function resolvePanels(order: unknown, hidden: unknown): PagePanels {
  const placed = keys(order);
  for (const [i, k] of PANELS.entries()) {
    if (placed.includes(k)) continue;
    // By now every panel before this one in the usual order is on the page.
    if (i === 0) placed.push(k);
    else placed.splice(placed.indexOf(PANELS[i - 1]) + 1, 0, k);
  }
  return { order: placed, hidden: keys(hidden) };
}

/** The panels a page shows, top to bottom. */
export function visiblePanels(panels: PagePanels): PanelKey[] {
  return panels.order.filter((k) => !panels.hidden.includes(k));
}

/** What to store: nothing when the page is in the usual order with nothing hidden. */
export function panelsToStore(panels: PagePanels): { order: PanelKey[]; hidden: PanelKey[] } {
  const usual = panels.order.length === PANELS.length && panels.order.every((k, i) => k === PANELS[i]);
  return { order: usual ? [] : panels.order, hidden: panels.order.filter((k) => panels.hidden.includes(k)) };
}

/** Names as typed, tidied: spaces folded, blanks dropped, one of each, cut to the limits. */
export function cleanNames(names: readonly string[], max = FAVORITES_MAX): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of names) {
    const name = raw.replace(/\s+/g, " ").trim().slice(0, FAVORITE_NAME_MAX).trim();
    if (!name || seen.has(name.toLowerCase())) continue;
    seen.add(name.toLowerCase());
    out.push(name);
    if (out.length === max) break;
  }
  return out;
}

/** Answers from anything stored or sent: known questions, one of each, blanks dropped. */
export function parsePrompts(raw: unknown): PromptAnswer[] {
  const out: PromptAnswer[] = [];
  for (const item of Array.isArray(raw) ? raw : []) {
    if (!item || typeof item !== "object") continue;
    const { key, answer } = item as Record<string, unknown>;
    if (typeof key !== "string" || !PROMPT_KEYS.has(key) || typeof answer !== "string") continue;
    const text = answer.replace(/\s+/g, " ").trim().slice(0, PROMPT_ANSWER_MAX).trim();
    if (!text || out.some((p) => p.key === key)) continue;
    out.push({ key: key as PromptKey, answer: text });
    if (out.length === PROMPTS_MAX) break;
  }
  return out;
}

const strings = (raw: unknown): string[] => (Array.isArray(raw) ? raw.filter((v): v is string => typeof v === "string") : []);

export interface Favorites {
  authors: string[];
  series: string[];
}

export function parseFavorites(raw: unknown): Favorites {
  const f = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  return { authors: cleanNames(strings(f.authors)), series: cleanNames(strings(f.series)) };
}

export interface FeaturedReview extends SpaceBook {
  /** 1 to 10 (half stars), or null when they wrote without rating. */
  rating: number | null;
  review: string;
  has_spoilers: boolean;
}

export interface FeaturedShelf {
  id: string;
  name: string;
  description: string | null;
  /** How many books are on the shelf (more than `books` when it's a long one). */
  count: number;
  books: SpaceBook[];
}

/**
 * The names that come up most in a list (authors or series across your library), most
 * frequent first, leaving out ones already chosen. For "From your library" suggestions.
 */
export function suggestNames(all: readonly string[], chosen: readonly string[], limit = 8): string[] {
  const taken = new Set(chosen.map((c) => c.toLowerCase()));
  const counts = new Map<string, { name: string; n: number; first: number }>();
  all.forEach((raw, i) => {
    const name = raw.replace(/\s+/g, " ").trim();
    if (!name || name.length > FAVORITE_NAME_MAX || taken.has(name.toLowerCase())) return;
    const entry = counts.get(name.toLowerCase());
    if (entry) entry.n += 1;
    else counts.set(name.toLowerCase(), { name, n: 1, first: i });
  });
  return [...counts.values()]
    .sort((a, b) => b.n - a.n || a.first - b.first)
    .slice(0, limit)
    .map((e) => e.name);
}

/** A long review cut at a word for the page; `cut` says there's more on the book's page. */
export function reviewExcerpt(review: string, max = REVIEW_EXCERPT_MAX): { text: string; cut: boolean } {
  const text = review.trim();
  if (text.length <= max) return { text, cut: false };
  const head = text.slice(0, max);
  const space = head.lastIndexOf(" ");
  return { text: `${(space > max * 0.6 ? head.slice(0, space) : head).trimEnd()}…`, cut: true };
}

/** "12 books", "1 book". */
export function shelfCount(count: number): string {
  return `${count} ${count === 1 ? "book" : "books"}`;
}

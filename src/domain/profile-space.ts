/**
 * Your profile as your own space: a status line, a theme, a theme book, Top 8 Books and a
 * guestbook. The database decides who sees what (profile_space(), guestbook_entries RLS);
 * this holds the presets, the limits and the wording. Mirrored on iPhone in
 * ios/Aurora/Domain/ProfileSpace.swift.
 */

import {
  DEFAULT_PANELS,
  parseFavorites,
  parsePrompts,
  resolvePanels,
  type Favorites,
  type FeaturedReview,
  type FeaturedShelf,
  type PagePanels,
  type PromptAnswer,
} from "./profile-showcase";

export const STATUS_MAX = 80;
export const THEME_NOTE_MAX = 140;
export const GUESTBOOK_MAX = 280;
export const TOP_BOOKS_MAX = 8;
/** A status line that isn't pinned stops showing after this many days. */
export const STATUS_DAYS = 7;

export const BACKDROPS = ["glow", "cover", "library", "rain", "night", "meadow", "sunset"] as const;
/** A preset backdrop, or "custom": any color you pick (backdropColor). */
export type Backdrop = (typeof BACKDROPS)[number] | "custom";
export const ACCENTS = ["cream", "rose", "amber", "sage", "sky", "lilac"] as const;
/** A preset accent, or "custom": any color you pick (accentColor), made readable in app-theme.ts. */
export type Accent = (typeof ACCENTS)[number] | "custom";
export const HEADING_FONTS = ["serif", "sans", "rounded", "mono"] as const;
export type HeadingFont = (typeof HEADING_FONTS)[number];
/** What cards are made of: see-through (your backdrop shows), the app's own solid card, your accent, or any color (cardColor). */
export const CARD_STYLES = ["match", "plain", "accent", "custom"] as const;
export type CardStyle = (typeof CARD_STYLES)[number];

export const BACKDROP_LABELS: Record<(typeof BACKDROPS)[number], string> = {
  glow: "Book Worms",
  cover: "Book cover",
  library: "Old library",
  rain: "Rainy window",
  night: "Night sky",
  meadow: "Meadow",
  sunset: "Sunset",
};
export const ACCENT_LABELS: Record<(typeof ACCENTS)[number], string> = {
  cream: "Cream",
  rose: "Rose",
  amber: "Amber",
  sage: "Sage",
  sky: "Sky",
  lilac: "Lilac",
};
export const CARD_LABELS: Record<CardStyle, string> = {
  match: "See-through",
  plain: "Solid",
  accent: "Accent",
  custom: "Custom",
};
export const CARD_HINTS: Record<CardStyle, string> = {
  match: "Your backdrop shows through your cards.",
  plain: "Dark cards on Night, light ones on Paper, whatever your backdrop is.",
  accent: "Your cards take your accent color, deep on Night and pale on Paper so text stays easy to read.",
  custom: "Any color you like, deep on Night and pale on Paper so text stays easy to read.",
};
export const FONT_LABELS: Record<HeadingFont, string> = {
  serif: "Classic",
  sans: "Clean",
  rounded: "Rounded",
  mono: "Typewriter",
};

export interface PageTheme {
  backdrop: Backdrop;
  accent: Accent;
  font: HeadingFont;
  /** "#rrggbb" when accent is "custom", else null. */
  accentColor: string | null;
  /** "#rrggbb" when backdrop is "custom", else null. */
  backdropColor: string | null;
  cards: CardStyle;
  /** "#rrggbb" when cards is "custom", else null. */
  cardColor: string | null;
}
export const DEFAULT_THEME: PageTheme = { backdrop: "glow", accent: "cream", font: "serif", accentColor: null, backdropColor: null, cards: "match", cardColor: null };

export interface SpaceBook {
  id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
}

/** Your Top 8 with a book added at the end: never twice, never a ninth. */
export const addFavorite = (books: SpaceBook[], book: SpaceBook): SpaceBook[] =>
  books.length >= TOP_BOOKS_MAX || books.some((b) => b.id === book.id) ? books : [...books, book];

export interface ProfileSpace {
  status: { text: string; set_at: string; pinned: boolean } | null;
  theme: PageTheme;
  /** False when the viewer can't see this reader's library: no Top 8, no theme book. */
  shows_books: boolean;
  top_books: SpaceBook[];
  theme_book: (SpaceBook & { note: string | null }) | null;
  /** How the owner arranged the page: every panel in their order, and the ones they hid. */
  panels: PagePanels;
  favorites: Favorites;
  prompts: PromptAnswer[];
  /** Null when there's none, or the viewer can't see this reader's library. */
  featured_review: FeaturedReview | null;
  featured_shelf: FeaturedShelf | null;
}

export const EMPTY_SPACE: ProfileSpace = {
  status: null,
  theme: DEFAULT_THEME,
  shows_books: false,
  top_books: [],
  theme_book: null,
  panels: DEFAULT_PANELS,
  favorites: { authors: [], series: [] },
  prompts: [],
  featured_review: null,
  featured_shelf: null,
};

/** "#A1b2C3" or "a1b2c3" as "#a1b2c3"; null for anything else. */
export function normalizeHex(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const m = value.trim().toLowerCase().match(/^#?([0-9a-f]{6})$/);
  return m ? `#${m[1]}` : null;
}

const pick = <T extends string>(list: readonly T[], value: unknown, fallback: T): T =>
  typeof value === "string" && (list as readonly string[]).includes(value) ? (value as T) : fallback;

/**
 * A theme from anything stored or sent, unknown values falling back to the defaults. A custom
 * color without a valid "#rrggbb" falls back too, so a bad value never reaches the page.
 */
export function parseTheme(raw: unknown): PageTheme {
  const t = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  const accentColor = normalizeHex(t.accent_color ?? t.accentColor);
  const backdropColor = normalizeHex(t.backdrop_color ?? t.backdropColor);
  const cardColor = normalizeHex(t.card_color ?? t.cardColor);
  const cards = pick(CARD_STYLES, t.card_style ?? t.cards, "match");
  const customAccent = t.accent === "custom" && !!accentColor;
  const customBackdrop = t.backdrop === "custom" && !!backdropColor;
  return {
    backdrop: customBackdrop ? "custom" : pick(BACKDROPS, t.backdrop, "glow"),
    accent: customAccent ? "custom" : pick(ACCENTS, t.accent, "cream"),
    font: pick(HEADING_FONTS, t.font ?? t.heading_font, "serif"),
    accentColor: customAccent ? accentColor : null,
    backdropColor: customBackdrop ? backdropColor : null,
    cards: cards === "custom" && !cardColor ? "match" : cards,
    cardColor: cards === "custom" ? cardColor : null,
  };
}

export function parseBook(raw: unknown): SpaceBook | null {
  if (!raw || typeof raw !== "object") return null;
  const b = raw as Record<string, unknown>;
  if (typeof b.id !== "string" || typeof b.title !== "string") return null;
  return {
    id: b.id,
    title: b.title,
    authors: Array.isArray(b.authors) ? b.authors.filter((a): a is string => typeof a === "string") : [],
    cover_url: typeof b.cover_url === "string" ? b.cover_url : null,
  };
}

/** What profile_space() returned (null across a block, or before the migration is live). */
export function parseSpace(raw: unknown): ProfileSpace {
  if (!raw || typeof raw !== "object") return EMPTY_SPACE;
  const s = raw as Record<string, unknown>;
  const status = s.status && typeof s.status === "object" ? (s.status as Record<string, unknown>) : null;
  const themeBook = parseBook(s.theme_book);
  const note = (s.theme_book as Record<string, unknown> | null)?.note;
  return {
    status:
      status && typeof status.text === "string"
        ? { text: status.text, set_at: String(status.set_at ?? ""), pinned: status.pinned === true }
        : null,
    theme: parseTheme(s.theme),
    shows_books: s.shows_books === true,
    top_books: (Array.isArray(s.top_books) ? s.top_books : []).map(parseBook).filter((b): b is SpaceBook => !!b),
    theme_book: themeBook ? { ...themeBook, note: typeof note === "string" && note ? note : null } : null,
    panels: resolvePanels((s.panels as Record<string, unknown> | null)?.order, (s.panels as Record<string, unknown> | null)?.hidden),
    favorites: parseFavorites(s.favorites),
    prompts: parsePrompts(s.prompts),
    featured_review: parseFeaturedReview(s.featured_review),
    featured_shelf: parseFeaturedShelf(s.featured_shelf),
  };
}

function parseFeaturedReview(raw: unknown): FeaturedReview | null {
  const book = parseBook(raw);
  const r = raw as Record<string, unknown> | null;
  if (!book || typeof r?.review !== "string" || !r.review.trim()) return null;
  const rating = Number(r.rating);
  return { ...book, rating: r.rating != null && Number.isFinite(rating) ? rating : null, review: r.review, has_spoilers: r.has_spoilers === true };
}

function parseFeaturedShelf(raw: unknown): FeaturedShelf | null {
  if (!raw || typeof raw !== "object") return null;
  const f = raw as Record<string, unknown>;
  if (typeof f.id !== "string" || typeof f.name !== "string") return null;
  const books = (Array.isArray(f.books) ? f.books : []).map(parseBook).filter((b): b is SpaceBook => !!b);
  return {
    id: f.id,
    name: f.name,
    description: typeof f.description === "string" && f.description ? f.description : null,
    count: Math.max(books.length, Number(f.count) || 0),
    books,
  };
}

/**
 * The books a theme glows with, behind the page and, across the app, behind every screen: the theme
 * book first (or the first Top 8 book), then the rest of the Top 8 as the softer shelf glow. A
 * theme with a color is tinted by them; "Book cover" is nothing but them. Empty for the app's own
 * look, or when the viewer can't see this reader's books: then only the theme's color is left, or
 * the Aurora glow.
 */
export function backdropBooks(space: Pick<ProfileSpace, "top_books"> & { theme: PageTheme; theme_book: ProfileSpace["theme_book"] | SpaceBook }): SpaceBook[] {
  if (space.theme.backdrop === "glow") return [];
  const lead = space.theme_book ?? space.top_books[0];
  if (!lead) return [];
  return [lead, ...space.top_books.filter((b) => b.id !== lead.id)];
}

/** Under the backdrop in the editor, with any theme but the app's own: whose cover glows, and where. */
export function coverGlowLine(title: string | null | undefined, appWide: boolean): string {
  const glows = appWide ? "and app glow" : "glows";
  return title
    ? `Your page ${glows} with the colors of ${title}.`
    : `Pick a theme book or a Top 8 book and your page ${glows} with its cover.`;
}

export const THEME_BOOK_HINT =
  "One book that sums you up, shown big near the top of your page, with a line about it. Its cover glows behind your page and app with any theme but Book Worms.";

/** Spaces folded, trimmed, cut to the limit; empty means "no status". */
export function cleanLine(text: string, max: number): string {
  return text.replace(/\s+/g, " ").trim().slice(0, max);
}

/** "Set today", "Set 3 days ago", "Pinned". */
export function statusAge(status: { set_at: string; pinned: boolean }, now: Date = new Date()): string {
  if (status.pinned) return "Pinned";
  const set = new Date(status.set_at);
  if (Number.isNaN(set.getTime())) return "";
  const days = Math.floor((now.getTime() - set.getTime()) / 86_400_000);
  if (days <= 0) return "Set today";
  if (days === 1) return "Set yesterday";
  return `Set ${days} days ago`;
}

/** When an unpinned status disappears, for the editor: "Shows until Dec 22". */
export function statusUntil(setAt: string | null, now: Date = new Date()): string {
  const start = setAt ? new Date(setAt) : now;
  const end = new Date((Number.isNaN(start.getTime()) ? now : start).getTime() + STATUS_DAYS * 86_400_000);
  return `Shows until ${new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric" }).format(end)}`;
}

/** A guestbook note's time: "Just now", "5 min ago", "3 h ago", "Dec 12". */
export function noteTime(createdAt: string, now: Date = new Date()): string {
  const at = new Date(createdAt);
  const minutes = Math.floor((now.getTime() - at.getTime()) / 60_000);
  if (minutes < 1) return "Just now";
  if (minutes < 60) return `${minutes} min ago`;
  if (minutes < 24 * 60) return `${Math.floor(minutes / 60)} h ago`;
  const sameYear = at.getFullYear() === now.getFullYear();
  return new Intl.DateTimeFormat("en-US", sameYear ? { month: "short", day: "numeric" } : { month: "short", day: "numeric", year: "numeric" }).format(at);
}

/** The guestbook's title on someone's page. */
export function guestbookTitle(firstName: string, isMe: boolean): string {
  return isMe ? "Your guestbook" : `${firstName}'s guestbook`;
}

/** What the database's rate limit and policies mean, in words. */
export function guestbookError(message: string | undefined): string {
  if (message?.includes("guestbook_rate_limit")) return "You've left a lot of notes today. Try again tomorrow.";
  if (message?.includes("row-level security")) return "Only friends can sign this guestbook.";
  return "Couldn't post that note. Try again.";
}

/** Top 8 after moving the book at `from` to `to` (both 0-based). */
export function moveBook<T>(list: T[], from: number, to: number): T[] {
  if (from === to || from < 0 || to < 0 || from >= list.length || to >= list.length) return list;
  const next = [...list];
  const [moved] = next.splice(from, 1);
  next.splice(to, 0, moved);
  return next;
}

/**
 * Your profile as your own space: a status line, a theme, a theme book, Top 8 Books and a
 * guestbook. The database decides who sees what (profile_space(), guestbook_entries RLS);
 * this holds the presets, the limits and the wording. Mirrored on iPhone in
 * ios/Aurora/Domain/ProfileSpace.swift.
 */

export const STATUS_MAX = 80;
export const THEME_NOTE_MAX = 140;
export const GUESTBOOK_MAX = 280;
export const TOP_BOOKS_MAX = 8;
/** A status line that isn't pinned stops showing after this many days. */
export const STATUS_DAYS = 7;

export const BACKDROPS = ["glow", "cover", "library", "rain", "night", "meadow", "sunset"] as const;
export type Backdrop = (typeof BACKDROPS)[number];
export const ACCENTS = ["cream", "rose", "amber", "sage", "sky", "lilac"] as const;
export type Accent = (typeof ACCENTS)[number];
export const HEADING_FONTS = ["serif", "sans", "rounded", "mono"] as const;
export type HeadingFont = (typeof HEADING_FONTS)[number];

export const BACKDROP_LABELS: Record<Backdrop, string> = {
  glow: "Aurora",
  cover: "Book cover",
  library: "Old library",
  rain: "Rainy window",
  night: "Night sky",
  meadow: "Meadow",
  sunset: "Sunset",
};
export const ACCENT_LABELS: Record<Accent, string> = {
  cream: "Cream",
  rose: "Rose",
  amber: "Amber",
  sage: "Sage",
  sky: "Sky",
  lilac: "Lilac",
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
}
export const DEFAULT_THEME: PageTheme = { backdrop: "glow", accent: "cream", font: "serif" };

export interface SpaceBook {
  id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
}

export interface ProfileSpace {
  status: { text: string; set_at: string; pinned: boolean } | null;
  theme: PageTheme;
  /** False when the viewer can't see this reader's library: no Top 8, no theme book. */
  shows_books: boolean;
  top_books: SpaceBook[];
  theme_book: (SpaceBook & { note: string | null }) | null;
}

export const EMPTY_SPACE: ProfileSpace = { status: null, theme: DEFAULT_THEME, shows_books: false, top_books: [], theme_book: null };

const pick = <T extends string>(list: readonly T[], value: unknown, fallback: T): T =>
  typeof value === "string" && (list as readonly string[]).includes(value) ? (value as T) : fallback;

/** A theme from anything stored or sent, unknown values falling back to the defaults. */
export function parseTheme(raw: unknown): PageTheme {
  const t = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  return {
    backdrop: pick(BACKDROPS, t.backdrop, "glow"),
    accent: pick(ACCENTS, t.accent, "cream"),
    font: pick(HEADING_FONTS, t.font ?? t.heading_font, "serif"),
  };
}

function parseBook(raw: unknown): SpaceBook | null {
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
  };
}

/**
 * The books a "Book cover" backdrop glows with: the theme book first (or the first Top 8 book),
 * then the rest of the Top 8 as the softer shelf glow. Empty for any other backdrop, or when the
 * viewer can't see this reader's books, and the page falls back to the Aurora glow.
 */
export function backdropBooks(space: ProfileSpace): SpaceBook[] {
  if (space.theme.backdrop !== "cover") return [];
  const lead = space.theme_book ?? space.top_books[0];
  if (!lead) return [];
  return [lead, ...space.top_books.filter((b) => b.id !== lead.id)];
}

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

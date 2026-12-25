
// Account settings: the values the website and the iPhone app both read from `user_settings`.
// A reader with no row gets DEFAULT_SETTINGS. Keep in step with the CHECKs in
// supabase/migrations/20261210000300_account_settings.sql (icon_size: 20270201000100) and
// ios/Aurora/Settings.

export const THEMES = ["night", "paper", "system"] as const;
export const BACKDROP_STYLES = ["cover", "calm", "plain"] as const;
export const ICON_SIZES = ["standard", "large"] as const;
export const PROGRESS_UNITS = ["page", "percent"] as const;
export const FORMATS = ["physical", "ebook", "audiobook"] as const;
export const SHELF_VISIBILITY = ["everyone", "friends_and_clubs", "friends", "only_me"] as const;
export const FRIEND_REQUESTS = ["everyone", "clubmates", "nobody"] as const;
export const MESSAGES_FROM = ["friends", "nobody"] as const;

export type ThemeSetting = (typeof THEMES)[number];
export type BackdropStyle = (typeof BACKDROP_STYLES)[number];
export type IconSize = (typeof ICON_SIZES)[number];

export interface UserSettings {
  theme: ThemeSetting;
  backdrop_style: BackdropStyle;
  /** 0–150, where 100 is the designed look. */
  backdrop_intensity: number;
  /**
   * Standard or large icons in the app's own chrome: the website's header buttons, and on
   * iPhone the Duo's tab rail, toolbar buttons and sheet close button (IconMetrics.swift).
   */
  icon_size: IconSize;
  default_format: (typeof FORMATS)[number] | null;
  progress_unit: (typeof PROGRESS_UNITS)[number];
  default_spoiler_shield: boolean;
  shelf_visibility: (typeof SHELF_VISIBILITY)[number];
  friend_requests_from: (typeof FRIEND_REQUESTS)[number];
  /** Private messages: friends only, or nobody. A club's chat is for its members either way. */
  messages_from: (typeof MESSAGES_FROM)[number];
  /** Friends see a green ring on your picture while you read or just after you log, and when you were last active. */
  show_reading_now: boolean;
  /** Anonymous usage stats (Settings → Help improve Book Worms). One switch for every device. */
  share_usage_stats: boolean;
  /**
   * The weekly "Picked for you" list in Discover. Making it sends the reader's shelf to
   * Anthropic; off means nothing is sent and no list is kept (the database enforces both).
   */
  weekly_picks: boolean;
}

/**
 * How your own app looks, whoever's page you're on: picked with your page's theme (Customize
 * your page > Theme) so there's one place for it, saved with your settings, seen only by you.
 */
export type AppLook = Pick<UserSettings, "theme" | "backdrop_style" | "backdrop_intensity">;

export const appLook = ({ theme, backdrop_style, backdrop_intensity }: UserSettings): AppLook => ({ theme, backdrop_style, backdrop_intensity });

export const sameLook = (a: AppLook, b: AppLook): boolean =>
  a.theme === b.theme && a.backdrop_style === b.backdrop_style && a.backdrop_intensity === b.backdrop_intensity;

export const DEFAULT_SETTINGS: UserSettings = {
  theme: "night",
  backdrop_style: "cover",
  backdrop_intensity: 100,
  icon_size: "standard",
  default_format: null,
  progress_unit: "page",
  default_spoiler_shield: true,
  shelf_visibility: "friends_and_clubs",
  friend_requests_from: "everyone",
  messages_from: "friends",
  show_reading_now: true,
  share_usage_stats: true,
  weekly_picks: true,
};

export const SETTINGS_COLUMNS =
  "theme, backdrop_style, backdrop_intensity, icon_size, default_format, progress_unit, default_spoiler_shield, shelf_visibility, friend_requests_from, messages_from, show_reading_now, share_usage_stats, weekly_picks";

export const LABELS = {
  theme: { night: "Night", paper: "Paper", system: "Match device" },
  backdrop_style: { cover: "Full", calm: "Calm", plain: "Off" },
  backdrop_style_hint: {
    cover: "A cover glows behind the page, with more books along the bottom: the book you're reading, or your theme book with the Book cover theme.",
    calm: "Only the soft wash of that cover at the top. Nothing along the bottom, nothing moving.",
    plain: "No covers behind the page, only your backdrop.",
  },
  icon_size: { standard: "Standard", large: "Large" },
  format: { physical: "Paper", ebook: "Ebook", audiobook: "Audiobook" },
  progress_unit: { page: "Pages", percent: "Percent" },
  shelf_visibility: {
    everyone: "Anyone on Book Worms",
    friends_and_clubs: "Friends and clubmates",
    friends: "Friends only",
    only_me: "Only me",
  },
  friend_requests_from: { everyone: "Anyone", clubmates: "People in my clubs", nobody: "Nobody" },
  messages_from: { friends: "Friends", nobody: "No one" },
} as const;

/** Under Night or Paper and the cover glow (Customize your page > Theme). The iPhone app says the same. */
export const MODE_HINT = "For your whole app, on the website and the iPhone app. Friends see your page in the one they use.";
export const GLOW_HINT = "Only you see it.";

/** Under "Icon size" (Settings → Appearance), on the website. The iPhone app says what changes there. */
export const ICON_SIZE_HINT =
  "Large makes the bell and settings buttons at the top of every page bigger. In the iPhone app it makes the toolbar icons bigger, and the tab rail on an iPhone Duo.";

/** Under "Who can message me" (Settings → Privacy). The iPhone app says the same. */
export const MESSAGES_FROM_HINT = "Only friends can ever message you. No one also stops you from writing to them. Your clubs' chats aren't affected.";

/** Under the "Picked for you each week" switch (Settings → Privacy). The iPhone app says the same. */
export const WEEKLY_PICKS_HINT =
  "Claude, an AI model made by Anthropic, picks books for Discover from your library (titles, authors, ratings and moods) and what you told Discover. Never your name or email. Switch it off and nothing is sent, and your current list is removed.";

export const MAX_GENRES = 12;

/** "Fantasy, sci-fi,  Mystery, fantasy" → ["Fantasy", "Sci-fi", "Mystery"]: trimmed, de-duplicated, capped. */
export function parseGenres(input: string | string[]): string[] {
  const raw = Array.isArray(input) ? input : input.split(/[,\n]/);
  const seen = new Set<string>();
  const out: string[] = [];
  for (const piece of raw) {
    const g = piece.trim().replace(/\s+/g, " ").slice(0, 32);
    if (!g) continue;
    const key = g.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(g[0].toUpperCase() + g.slice(1));
    if (out.length === MAX_GENRES) break;
  }
  return out;
}

export const SUGGESTED_GENRES = [
  "Fantasy",
  "Science fiction",
  "Mystery",
  "Thriller",
  "Romance",
  "Literary fiction",
  "Historical fiction",
  "Horror",
  "Nonfiction",
  "Memoir",
  "Graphic novels",
  "Poetry",
];

/** Backdrop opacity multiplier (CSS var) for an intensity setting. */
export function backdropScale(settings: Pick<UserSettings, "backdrop_style" | "backdrop_intensity">): number {
  if (settings.backdrop_style === "plain") return 0;
  return Math.round(settings.backdrop_intensity) / 100;
}

/** The progress input a new log opens with, given the book's format and the reader's preference. */
export function preferredProgressMode(
  format: (typeof FORMATS)[number] | null,
  unit: UserSettings["progress_unit"],
): "page" | "percent" | "time" | "left" {
  if (format === "audiobook") return "left";
  return unit;
}

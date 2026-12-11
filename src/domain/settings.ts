import { z } from "zod";

// Account settings: the values the website and the iPhone app both read from `user_settings`.
// A reader with no row gets DEFAULT_SETTINGS. Keep in step with the CHECKs in
// supabase/migrations/20261210000300_account_settings.sql and ios/Aurora/Settings.

export const THEMES = ["night", "paper", "system"] as const;
export const BACKDROP_STYLES = ["cover", "calm", "plain"] as const;
export const PROGRESS_UNITS = ["page", "percent"] as const;
export const FORMATS = ["physical", "ebook", "audiobook"] as const;
export const SHELF_VISIBILITY = ["everyone", "friends_and_clubs", "friends", "only_me"] as const;
export const FRIEND_REQUESTS = ["everyone", "clubmates", "nobody"] as const;

export type ThemeSetting = (typeof THEMES)[number];
export type BackdropStyle = (typeof BACKDROP_STYLES)[number];

export interface UserSettings {
  theme: ThemeSetting;
  backdrop_style: BackdropStyle;
  /** 0–150, where 100 is the designed look. */
  backdrop_intensity: number;
  default_format: (typeof FORMATS)[number] | null;
  progress_unit: (typeof PROGRESS_UNITS)[number];
  default_spoiler_shield: boolean;
  shelf_visibility: (typeof SHELF_VISIBILITY)[number];
  friend_requests_from: (typeof FRIEND_REQUESTS)[number];
  /** Friends see a green ring on your photo while your book is open in the app. */
  show_reading_now: boolean;
}

export const DEFAULT_SETTINGS: UserSettings = {
  theme: "night",
  backdrop_style: "cover",
  backdrop_intensity: 100,
  default_format: null,
  progress_unit: "page",
  default_spoiler_shield: true,
  shelf_visibility: "friends_and_clubs",
  friend_requests_from: "everyone",
  show_reading_now: true,
};

export const SETTINGS_COLUMNS =
  "theme, backdrop_style, backdrop_intensity, default_format, progress_unit, default_spoiler_shield, shelf_visibility, friend_requests_from, show_reading_now";

export const LABELS = {
  theme: { night: "Night", paper: "Paper", system: "Match device" },
  backdrop_style: { cover: "Cover glow", calm: "Calm", plain: "Plain" },
  backdrop_style_hint: {
    cover: "Your current book's cover, blurred behind the page, with your shelf glowing along the bottom.",
    calm: "Just the soft cover wash. No shelf glow or drifting dust.",
    plain: "A flat background.",
  },
  format: { physical: "Paper", ebook: "Ebook", audiobook: "Audiobook" },
  progress_unit: { page: "Pages", percent: "Percent" },
  shelf_visibility: {
    everyone: "Anyone on Book Worms",
    friends_and_clubs: "Friends and clubmates",
    friends: "Friends only",
    only_me: "Only me",
  },
  friend_requests_from: { everyone: "Anyone", clubmates: "People in my clubs", nobody: "Nobody" },
} as const;

/** Whatever a client sent, as a complete settings object (unknown or bad values fall back). */
export function normalizeSettings(row: Partial<Record<keyof UserSettings, unknown>> | null | undefined): UserSettings {
  const parsed = settingsSchema.partial().safeParse(row ?? {});
  const data = parsed.success ? parsed.data : {};
  return { ...DEFAULT_SETTINGS, ...Object.fromEntries(Object.entries(data).filter(([, v]) => v !== undefined)) };
}

export const settingsSchema = z.object({
  theme: z.enum(THEMES),
  backdrop_style: z.enum(BACKDROP_STYLES),
  backdrop_intensity: z.coerce.number().int().min(0).max(150),
  default_format: z.enum(FORMATS).nullable(),
  progress_unit: z.enum(PROGRESS_UNITS),
  default_spoiler_shield: z.boolean(),
  shelf_visibility: z.enum(SHELF_VISIBILITY),
  friend_requests_from: z.enum(FRIEND_REQUESTS),
  show_reading_now: z.boolean(),
});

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

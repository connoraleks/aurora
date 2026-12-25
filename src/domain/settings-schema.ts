import { z } from "zod";
import {
  BACKDROP_STYLES,
  DEFAULT_SETTINGS,
  FORMATS,
  FRIEND_REQUESTS,
  ICON_SIZES,
  MESSAGES_FROM,
  PROGRESS_UNITS,
  SHELF_VISIBILITY,
  THEMES,
  type UserSettings,
} from "./settings";

// Kept apart from ./settings so client components that only need the constants and helpers
// there (the book page's progress logger, the settings forms) don't ship zod to the browser.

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
  icon_size: z.enum(ICON_SIZES),
  default_format: z.enum(FORMATS).nullable(),
  progress_unit: z.enum(PROGRESS_UNITS),
  default_spoiler_shield: z.boolean(),
  shelf_visibility: z.enum(SHELF_VISIBILITY),
  friend_requests_from: z.enum(FRIEND_REQUESTS),
  messages_from: z.enum(MESSAGES_FROM),
  show_reading_now: z.boolean(),
  share_usage_stats: z.boolean(),
  weekly_picks: z.boolean(),
});


/** The part of the settings that Customize your page saves with your theme. */
export const appLookSchema = settingsSchema.pick({ theme: true, backdrop_style: true, backdrop_intensity: true });

import { ask, type SharedCases } from "./shared-cases-ask";
import { DEFAULT_SETTINGS, LABELS, MAX_GENRES, MESSAGES_FROM_HINT, parseGenres, SUGGESTED_GENRES, WEEKLY_PICKS_HINT } from "./settings";
import { libraryAudience, SHELF_VISIBILITY_LABEL } from "./shelves";

// Settings and your account (shared-cases.ts says what these are for).

const CHOICES = {
  icon_size: LABELS.icon_size,
  default_format: LABELS.format,
  progress_unit: LABELS.progress_unit,
  shelf_visibility: LABELS.shelf_visibility,
  friend_requests_from: LABELS.friend_requests_from,
  messages_from: LABELS.messages_from,
} as const;

type Choice = keyof typeof CHOICES;

export const ACCOUNT_CASES: Record<string, SharedCases> = {
  /** Each question's answers in order, and the one somebody has who never chose. */
  "account-choices": ask("src/domain/settings.ts", Object.keys(CHOICES) as Choice[], (column) => ({
    choices: Object.entries(CHOICES[column]).map(([key, label]) => ({ key, label })),
    usual: DEFAULT_SETTINGS[column],
  })),
  "account-defaults": ask("src/domain/settings.ts", ["defaults"], () => {
    const { icon_size, default_format, progress_unit, default_spoiler_shield, shelf_visibility, friend_requests_from, messages_from, show_reading_now, share_usage_stats, weekly_picks } = DEFAULT_SETTINGS;
    return { icon_size, default_format, progress_unit, default_spoiler_shield, shelf_visibility, friend_requests_from, messages_from, show_reading_now, share_usage_stats, weekly_picks };
  }),
  "account-hints": ask("src/domain/settings.ts", ["messages_from", "weekly_picks"], (column) => (column === "messages_from" ? MESSAGES_FROM_HINT : WEEKLY_PICKS_HINT)),
  "favorite-genres": ask(
    "src/domain/settings.ts",
    [
      [],
      ["Fantasy", "sci-fi", "  Mystery ", "fantasy"],
      ["cozy   mystery", "\tslow\n burn", " ", ""],
      ["ñoir", "écriture", "\u00a0Poetry\u00a0"],
      ["a genre whose name goes on for longer than fits", "a genre whose name goes on for longer than most"],
      Array.from({ length: MAX_GENRES + 2 }, (_, n) => `genre ${n + 1}`),
    ],
    parseGenres,
  ),
  "suggested-genres": ask("src/domain/settings.ts", ["genres"], () => ({ genres: SUGGESTED_GENRES, most: MAX_GENRES })),
  "library-audience": ask("src/domain/shelves.ts", ["everyone", "friends_and_clubs", "friends", "only_me", "somebody_new", null], libraryAudience),
  "shelf-audience": ask("src/domain/shelves.ts", ["library", "private", "link"] as const, (key) => SHELF_VISIBILITY_LABEL[key]),
};

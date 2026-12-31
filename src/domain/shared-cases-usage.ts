import { ask, type SharedCases } from "./shared-cases-ask";
import { accountAge, buildSignal, countScreenOnce, PLATFORMS, SCREENS, TELEMETRYDECK_APP_ID, TELEMETRYDECK_URL, USAGE_EVENTS, USAGE_EXCLUDED_USERS, USAGE_PROPERTIES, USAGE_STATS_SALT } from "./usage-stats";

// What may be counted, and how (shared-cases.ts says what these are for).

const NOW = "2026-12-31T12:00:00Z";
const HOUR_MS = 3_600_000;
const hoursAgo = (hours: number) => new Date(Date.parse(NOW) - hours * HOUR_MS).toISOString();
const seen = (d: string, u: string, ...s: string[]) => JSON.stringify({ d, u, s });

export const USAGE_CASES: Record<string, SharedCases> = {
  "usage-names": ask("src/domain/usage-stats.ts", ["events", "screens", "excluded"] as const, (what) => ({ events: USAGE_EVENTS, screens: SCREENS, excluded: USAGE_EXCLUDED_USERS })[what]),
  "usage-address": ask("src/domain/usage-stats.ts", ["app", "url", "salt"] as const, (what) => ({ app: TELEMETRYDECK_APP_ID, url: TELEMETRYDECK_URL, salt: USAGE_STATS_SALT })[what]),
  /** Each signal's details, and the values each can have. */
  "usage-details": ask("src/domain/usage-stats.ts", USAGE_EVENTS, (event) => USAGE_PROPERTIES[event]),
  "usage-account-age": ask("src/domain/usage-stats.ts", [null, "yesterday", ...[-5, 0, 23, 24, 167, 168, 719, 720, 9000].map(hoursAgo)], (made) => accountAge(made, new Date(NOW))),
  "usage-screens": ask(
    "src/domain/usage-stats.ts",
    [
      null,
      "not json",
      "[]",
      seen("2026-12-31", "ana", "Library"),
      seen("2026-12-31", "ana", "Library", "Home"),
      seen("2026-12-30", "ana", "Home"),
      seen("2026-12-31", "leo", "Home"),
      `{"d":"2026-12-31","u":"ana","s":[1,"Library"]}`,
    ],
    (stored) => countScreenOnce(stored, "Home", "2026-12-31", "ana"),
  ),
  "usage-platform": ask("src/domain/usage-stats.ts", PLATFORMS, (platform) => buildSignal({ appID: "APP", clientUser: "ana", type: "Feedback.sent", platform, testMode: false }).payload),
};

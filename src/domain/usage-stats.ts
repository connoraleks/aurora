/**
 * Anonymous usage stats (TelemetryDeck), web + iPhone. The iPhone app mirrors this in
 * ios/Aurora/Services/UsageStats.swift: same event names, same screen names, same salt.
 *
 * What's sent: an event name, a screen name, the platform and app version, and a one-way hash
 * of the account id (so "how many people" works without knowing who). Never names, emails,
 * book titles, club names or anything typed. People can switch it off in Settings.
 */

/** Set once the TelemetryDeck app exists. Empty = nothing is ever sent. */
export const TELEMETRYDECK_APP_ID = "7E263679-739B-4B85-B3D4-3ADC5F8C6D26";

/** The organization's namespace endpoint (org namespace com.bookworms). */
export const TELEMETRYDECK_URL = "https://nom.telemetrydeck.com/v2/namespace/com.bookworms/";

/** Salt for the account-id hash. Changing it makes every person look new. */
export const USAGE_STATS_SALT = "bookworms-usage-v1";

/** Cookie (web) / AppStorage key (iPhone) holding "off" when someone opts out. */
export const USAGE_STATS_OPT_OUT = "aurora-usage-stats";

/** The funnel: from first visit to a reader who logs progress and talks in a club. */
export const USAGE_EVENTS = [
  "Screen.viewed",
  "Onboarding.finished",
  "Book.added",
  "Progress.logged",
  "Club.joined",
  "Feedback.sent",
  "Reader.opened",
] as const;
export type UsageEvent = (typeof USAGE_EVENTS)[number];

export type UsagePayload = Record<string, string | number | boolean>;

export interface Signal {
  appID: string;
  clientUser: string;
  sessionID?: string;
  type: UsageEvent;
  isTestMode: boolean;
  payload: UsagePayload;
}

export function buildSignal(input: {
  appID: string;
  clientUser: string;
  sessionID?: string;
  type: UsageEvent;
  platform: "web" | "ios";
  appVersion?: string;
  testMode: boolean;
  payload?: UsagePayload;
}): Signal {
  return {
    appID: input.appID,
    clientUser: input.clientUser,
    ...(input.sessionID ? { sessionID: input.sessionID } : {}),
    type: input.type,
    isTestMode: input.testMode,
    payload: {
      "BookWorms.platform": input.platform,
      ...(input.appVersion ? { "TelemetryDeck.AppInfo.version": input.appVersion } : {}),
      ...input.payload,
    },
  };
}

const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * The screen a path shows, in the same words the iPhone app uses ("Book", "Club discussion"),
 * so both platforms land in one chart. Ids, usernames and codes never leave the browser.
 */
export function screenName(pathname: string): string {
  const parts = pathname.split("?")[0].split("/").filter(Boolean);
  const [first, second, third, fourth] = parts;
  switch (first) {
    case undefined:
      return "Landing";
    case "home":
      return "Home";
    case "shelf":
      if (second === "import") return "Import";
      if (second === "discover") return "Discover";
      return "Library";
    case "books":
      if (!second) return "Find a book";
      return ID.test(second) ? "Book" : "Find a book";
    case "clubs":
      if (!second) return "Clubs";
      if (!third) return "Club";
      if (third === "books" && fourth) return "Club discussion";
      if (third === "meetings") return "Club meetings";
      if (third === "vote") return "Club vote";
      if (third === "polls") return "Club polls";
      if (third === "settings") return "Club settings";
      if (third === "wishlists") return "Club wishlists";
      return "Club";
    case "friends":
      return second === "league" ? "League" : "Friends";
    case "people":
      return second ? "Profile" : "People";
    case "profile":
      return "Customize page";
    case "stats":
      return "Stats";
    case "notifications":
      return "Notifications";
    case "settings":
      return "Settings";
    case "welcome":
      return "Welcome";
    case "sign-in":
      return "Sign in";
    case "join":
      return "Join a club";
    case "whats-new":
      return "What's new";
    case "reports":
      return "Reports inbox";
    case "acknowledgements":
      return "Acknowledgements";
    default:
      return "Other";
  }
}

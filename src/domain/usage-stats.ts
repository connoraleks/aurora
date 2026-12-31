/**
 * Anonymous usage stats (TelemetryDeck), web + iPhone + Android. The iPhone app mirrors this in
 * ios/Aurora/Services/UsageStats.swift and the Android app in android/rules/…/Usage.kt: same
 * event names, same screen names, same salt.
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

/**
 * Cookie (web) / AppStorage key (iPhone) present only when someone has switched stats off.
 * It is the one thing the website keeps in the browser for stats, and it holds the reader's
 * own choice: no visit id, no list of screens, no details cookie (EU cookie rules ask that
 * of anything a site doesn't strictly need).
 */
export const USAGE_STATS_OPT_OUT = "aurora-usage-stats";

/** The cookie's value when this browser was switched off before the switch was saved on the account. */
export const USAGE_OFF_ON_DEVICE = "off";
/** The cookie's value when it is a copy of the account's switch. */
export const USAGE_OFF_ON_ACCOUNT = "account-off";

/** Whether the opt-out cookie's value says stats are off (either kind). */
export function usageCookieOff(value: string | null | undefined): boolean {
  return value === USAGE_OFF_ON_DEVICE || value === USAGE_OFF_ON_ACCOUNT;
}

/** The same, from all of a browser's cookies in one string ("a=1; b=2"), as a page or a request has them. */
export function usageOffIn(cookies: string): boolean {
  const cookie = cookies.split(/; */).find((part) => part.startsWith(`${USAGE_STATS_OPT_OUT}=`));
  return usageCookieOff(cookie?.slice(USAGE_STATS_OPT_OUT.length + 1));
}

/**
 * Every signal, and the details each one carries. The plan and the questions they answer are in
 * `.telemetry/tracking-plan.yaml`. Every value comes from a fixed list below, never from
 * something a reader typed. The iPhone app mirrors the names (a test compares the two).
 */
export const USAGE_EVENTS = [
  "Screen.viewed",
  "Onboarding.finished",
  "Book.added",
  "Progress.logged",
  "Reader.opened",
  "Club.joined",
  "Discussion.posted",
  "Friend.requested",
  "Store.opened",
  "Search.noResults",
  "Error.shown",
  "Feedback.sent",
] as const;
export type UsageEvent = (typeof USAGE_EVENTS)[number];

/** Every screen name, for the website and both apps alike. Add new screens here first. */
export const SCREENS = [
  "Landing",
  "Sign in",
  "Welcome",
  "Join a club",
  "Home",
  "Library",
  "Find a book",
  "Search",
  "Author",
  "Series",
  "Book",
  "Give a book",
  "Discover",
  "Awards",
  "Help me pick",
  "Import",
  "Stats",
  "Reading history",
  "Books in numbers",
  "Goals",
  "Clubs",
  "Club",
  "Club discussion",
  "Club meetings",
  "Club vote",
  "Club polls",
  "Club settings",
  "Club wishlists",
  "Club library",
  "Club goal",
  "Club books",
  "Club members",
  "Friends",
  "League",
  "Lending shelf",
  "Buddy read",
  "Review",
  "Shelf",
  "Messages",
  "Chat",
  "People",
  "Profile",
  "Trophies",
  "Customize page",
  "Make it yours",
  "Widgets",
  "Notifications",
  "Settings",
  "Send feedback",
  "Acknowledgements",
  "What's new",
  "Reports inbox",
  "Reader",
  "Story so far",
  "Book places",
  "Other",
] as const;
export type ScreenName = (typeof SCREENS)[number];

export const BOOK_STATUSES = ["want_to_read", "reading", "finished", "did_not_finish"] as const;
/** Where a book was added from. "file" is the iPhone app tying a file on the phone to a book that wasn't on the list yet. */
export const BOOK_VIA = ["search", "book page", "discover", "club", "series", "file", "other"] as const;
export const BOOK_KINDS = ["book", "comic"] as const;
export const PROGRESS_FORMATS = ["physical", "ebook", "audiobook"] as const;
export const PROGRESS_MODES = ["page", "percent", "chapter", "time", "left", "finished"] as const;
export const PROGRESS_VIA = ["home", "book page", "club", "screenshot", "shortcut", "timer", "other"] as const;
export const READER_KINDS = ["book", "comic", "audiobook"] as const;
export const CLUB_VIA = ["invite link", "in-app invite", "created"] as const;
export const DISCUSSION_KINDS = ["comment", "reply", "reaction"] as const;
export const SEARCH_KINDS = ["book", "comic", "people"] as const;
/** The Get a copy links (ids from src/domain/get-a-copy.ts), plus the free downloads. */
export const STORE_NAMES = [
  "standard_ebooks",
  "gutenberg",
  "librivox",
  "libby",
  "hoopla",
  "bookshop",
  "kobo",
  "ebooks_com",
  "libro_fm",
  "kindle",
  "audible",
  "apple_books",
  "other",
] as const;

export type BookVia = (typeof BOOK_VIA)[number];
export type ProgressVia = (typeof PROGRESS_VIA)[number];
export type StoreName = (typeof STORE_NAMES)[number];

type Flag = "true" | "false";

/** What each signal carries. `Record<never, never>` = nothing beyond the shared details. */
export interface UsagePayloads {
  "Screen.viewed": { "Screen.name": ScreenName };
  "Onboarding.finished": Record<never, never>;
  "Book.added": {
    "Book.status": (typeof BOOK_STATUSES)[number];
    "Book.via": BookVia;
    "Book.kind": (typeof BOOK_KINDS)[number];
  };
  "Progress.logged": {
    "Progress.format": (typeof PROGRESS_FORMATS)[number];
    "Progress.mode": (typeof PROGRESS_MODES)[number];
    "Progress.via": ProgressVia;
    "Progress.finished": Flag;
  };
  "Reader.opened": { "Reader.kind": (typeof READER_KINDS)[number] };
  "Club.joined": { "Club.via": (typeof CLUB_VIA)[number] };
  "Discussion.posted": { "Discussion.kind": (typeof DISCUSSION_KINDS)[number] };
  "Friend.requested": Record<never, never>;
  "Store.opened": { "Store.name": StoreName };
  "Search.noResults": { "Search.kind": (typeof SEARCH_KINDS)[number] };
  "Error.shown": { "Screen.name": ScreenName };
  "Feedback.sent": Record<never, never>;
}

/** The payload argument: required when the signal carries details, absent when it doesn't. */
export type PayloadArgs<E extends UsageEvent> = keyof UsagePayloads[E] extends never ? [] : [UsagePayloads[E]];

/** The details each signal's payload may hold, and the values each may take (checked by a test on both platforms). */
export const USAGE_PROPERTIES: { [E in UsageEvent]: { [K in keyof UsagePayloads[E]]: readonly string[] } } = {
  "Screen.viewed": { "Screen.name": SCREENS },
  "Onboarding.finished": {},
  "Book.added": { "Book.status": BOOK_STATUSES, "Book.via": BOOK_VIA, "Book.kind": BOOK_KINDS },
  "Progress.logged": {
    "Progress.format": PROGRESS_FORMATS,
    "Progress.mode": PROGRESS_MODES,
    "Progress.via": PROGRESS_VIA,
    "Progress.finished": ["true", "false"],
  },
  "Reader.opened": { "Reader.kind": READER_KINDS },
  "Club.joined": { "Club.via": CLUB_VIA },
  "Discussion.posted": { "Discussion.kind": DISCUSSION_KINDS },
  "Friend.requested": {},
  "Store.opened": { "Store.name": STORE_NAMES },
  "Search.noResults": { "Search.kind": SEARCH_KINDS },
  "Error.shown": { "Screen.name": SCREENS },
  "Feedback.sent": {},
};

// ---------------------------------------------------------------------------
// Details sent with every signal
// ---------------------------------------------------------------------------

export const PLATFORMS = ["web", "ios", "android"] as const;
export const CHANNELS = ["web", "app store", "testflight", "google play"] as const;
/** Where each platform's copies come from. The iPhone app tells TestFlight's apart itself. */
const CHANNEL_OF = { web: "web", ios: "app store", android: "google play" } as const satisfies Record<(typeof PLATFORMS)[number], (typeof CHANNELS)[number]>;
export const LAYOUTS = ["phone", "folded", "unfolded", "tablet", "desktop"] as const;
export const USAGE_THEMES = ["night", "paper", "system"] as const;
export const ACCOUNT_AGES = ["first day", "first week", "first month", "older"] as const;
export type UsageLayout = (typeof LAYOUTS)[number];
export type UsageTheme = (typeof USAGE_THEMES)[number];
export type AccountAge = (typeof ACCOUNT_AGES)[number];

/**
 * The browser sends all three. A signal sent from the server (a finished action) carries the
 * account's age only: the server can't see the window or the theme, and no cookie tells it.
 */
export interface UsageContext {
  layout?: UsageLayout;
  theme?: UsageTheme;
  accountAge?: AccountAge;
}

/** The website's layout from the window's width (the same breakpoints as the page: sm 640, lg 1024). */
export function layoutForWidth(width: number): UsageLayout {
  return width < 640 ? "phone" : width < 1024 ? "tablet" : "desktop";
}

const DAY_MS = 86_400_000;

/** How long ago the account was made, as a bucket. The date itself is never sent. */
export function accountAge(createdAt: string | Date | null | undefined, now: Date = new Date()): AccountAge {
  const made = createdAt ? new Date(createdAt).getTime() : NaN;
  if (!Number.isFinite(made)) return "older";
  const days = (now.getTime() - made) / DAY_MS;
  return days < 1 ? "first day" : days < 7 ? "first week" : days < 30 ? "first month" : "older";
}

const oneOf = <T extends string>(list: readonly T[], value: unknown, fallback: T): T =>
  list.includes(value as T) ? (value as T) : fallback;

/** A fixed-list value, or the fallback: what keeps typed or tampered text out of a payload. */
export const fromList = oneOf;

// ---------------------------------------------------------------------------
// Screens count once a day
// ---------------------------------------------------------------------------

/** The iPhone app's UserDefaults key remembering which screens were counted today. */
export const USAGE_SCREENS_SEEN = "aurora-usage-screens";

/**
 * Whether to count this screen now: each screen counts once per person per day. TelemetryDeck's
 * free plan stops at 50,000 signals a month, and counting every opening would spend it on
 * repeats; "how many readers reach this screen" needs only the first. `stored` is what `next`
 * was last time (or null); `who` keeps two accounts apart. The iPhone app keeps `next` on the
 * phone, so it is once a day there; the website keeps it in memory only (nothing is saved in
 * the browser for stats), so there it is once a day per visit.
 */
export function countScreenOnce(stored: string | null, screen: string, day: string, who: string): { send: boolean; next: string } {
  let seen: string[] = [];
  try {
    const parsed = JSON.parse(stored ?? "null") as { d?: unknown; u?: unknown; s?: unknown } | null;
    if (parsed && parsed.d === day && parsed.u === who && Array.isArray(parsed.s)) seen = parsed.s.filter((x): x is string => typeof x === "string");
  } catch {
    // Unreadable: start the day again.
  }
  if (seen.includes(screen)) return { send: false, next: JSON.stringify({ d: day, u: who, s: seen }) };
  return { send: true, next: JSON.stringify({ d: day, u: who, s: [...seen, screen] }) };
}

// ---------------------------------------------------------------------------
// Accounts that never send
// ---------------------------------------------------------------------------

/**
 * Hashed ids (see hashUser) of accounts whose activity isn't a reader's: the App Review demo
 * account. Listed by hash so the repository never holds the id itself.
 */
export const USAGE_EXCLUDED_USERS: readonly string[] = [
  // The App Review demo account (username appreview).
  "c91e9fe6633e970cd50fceed29ef0fd8e5f0f795611d23a6283a7ccd26af65a4",
];

export type UsagePayload = Record<string, string | number | boolean>;

export interface Signal {
  appID: string;
  clientUser: string;
  sessionID?: string;
  type: UsageEvent;
  isTestMode: boolean;
  payload: UsagePayload;
}

export function buildSignal<E extends UsageEvent>(input: {
  appID: string;
  clientUser: string;
  sessionID?: string;
  type: E;
  platform: (typeof PLATFORMS)[number];
  appVersion?: string;
  context?: UsageContext;
  testMode: boolean;
  payload?: UsagePayloads[E];
}): Signal {
  return {
    appID: input.appID,
    clientUser: input.clientUser,
    ...(input.sessionID ? { sessionID: input.sessionID } : {}),
    type: input.type,
    isTestMode: input.testMode,
    payload: {
      "BookWorms.platform": input.platform,
      "BookWorms.channel": CHANNEL_OF[input.platform],
      ...(input.appVersion ? { "TelemetryDeck.AppInfo.version": input.appVersion } : {}),
      ...(input.context?.layout ? { "BookWorms.layout": input.context.layout } : {}),
      ...(input.context?.theme ? { "BookWorms.theme": input.context.theme } : {}),
      ...(input.context?.accountAge ? { "BookWorms.accountAge": input.context.accountAge } : {}),
      ...(input.payload as UsagePayload | undefined),
    },
  };
}

const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * The screen a path shows, in the same words the iPhone app uses ("Book", "Club discussion"),
 * so both platforms land in one chart. Ids, usernames and codes never leave the browser.
 */
export function screenName(pathname: string): ScreenName {
  const parts = pathname.split("?")[0].split("/").filter(Boolean);
  const [first, second, third, fourth] = parts;
  switch (first) {
    case undefined:
      return "Landing";
    case "home":
      return "Home";
    case "shelf":
      if (second === "import") return "Import";
      if (second === "discover") return third === "ask" ? "Help me pick" : third === "awards" ? "Awards" : "Discover";
      return "Library";
    case "books":
      if (!second) return "Find a book";
      if (third === "give") return "Give a book";
      return ID.test(second) ? "Book" : "Find a book";
    case "clubs":
      if (!second) return "Clubs";
      if (!third) return "Club";
      if (third === "books" && fourth) return "Club discussion";
      if (third === "books") return "Club books";
      if (third === "people") return "Club members";
      if (third === "meetings") return "Club meetings";
      if (third === "vote") return "Club vote";
      if (third === "polls") return "Club polls";
      if (third === "settings") return "Club settings";
      if (third === "wishlists") return "Club wishlists";
      if (third === "library") return "Club library";
      if (third === "goal") return "Club goal";
      return "Club";
    case "friends":
      if (second === "league") return "League";
      if (second === "lending") return "Lending shelf";
      // The full friends list, with search and suggestions (a sheet in the iPhone app).
      return second === "people" ? "People" : "Friends";
    case "buddy-reads":
      return second ? "Buddy read" : "Friends";
    // A friend's review with the replies under it.
    case "reviews":
      return second ? "Review" : "Friends";
    // A shelf's own page: its owner's sharing, or a friend's with cheers and replies.
    case "shelves":
      return second ? "Shelf" : "Library";
    case "messages":
      return second && second !== "new" ? "Chat" : "Messages";
    case "people":
      // A reader's books in numbers, and the books behind one of them.
      if (third === "numbers") return "Books in numbers";
      if (third === "trophies") return "Trophies";
      return second ? "Profile" : "People";
    case "profile":
      return "Customize page";
    case "make-it-yours":
      return "Make it yours";
    case "stats":
      if (second === "numbers") return "Books in numbers";
      return second === "history" ? "Reading history" : "Stats";
    case "goals":
      return "Goals";
    case "search":
      return "Search";
    case "authors":
      return "Author";
    case "series":
      return "Series";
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
    // The page friends vote on.
    case "pick":
      return "Help me pick";
    case "goal":
      return "Club goal";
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

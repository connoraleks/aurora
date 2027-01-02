import { cardFill, isCustomized, isWashed, pageColors, pagePlain, PRESETS, resolveAccent, shelfBackColor, shelfColorBack, shelfHaze, softOn, textMode, textTones, type Mode } from "./app-theme";
import { arrangedSections } from "./arrangement";
import { authErrorMessage, emailSchema, type AuthAction } from "./auth";
import type { BookcaseEntry, BookcaseStatus } from "./bookcase";
import { addDays, dayKey, daysBetween, shortDay, weekday } from "./days";
import { PICTURE_COLORS, PROFILE_PICTURES, starterPicture } from "./profile-picture";
import { DEFAULT_THEME, parseTheme, type PageTheme } from "./profile-space";
import { amountPercent, percentText, reachPercent, wholePercent } from "./progress";
import { formatStars } from "./reviews";
import { ACCOUNT_CASES } from "./shared-cases-account";
import { ACHIEVEMENTS_CASES } from "./shared-cases-achievements";
import { ACTIVITY_CASES } from "./shared-cases-activity";
import { ask, type SharedCases } from "./shared-cases-ask";
import { BOOK_CASES } from "./shared-cases-book";
import { BOOK_PEOPLE_CASES } from "./shared-cases-book-people";
import { BOOKPLATE_CASES } from "./shared-cases-bookplate";
import { BUDDY_READS_CASES } from "./shared-cases-buddy-reads";
import { CHAT_CASES } from "./shared-cases-chat";
import { CLUB_GOAL_CASES } from "./shared-cases-club-goals";
import { CLUB_LIBRARY_CASES } from "./shared-cases-club-library";
import { CLUB_LOOKS_CASES } from "./shared-cases-club-looks";
import { CLUB_SHOWING_CASES } from "./shared-cases-club-showing";
import { CLUB_TABS_CASES } from "./shared-cases-club-tabs";
import { CLUBS_CASES } from "./shared-cases-clubs";
import { COMPETITION_CASES } from "./shared-cases-competition";
import { CUSTOMIZE_CASES } from "./shared-cases-customize";
import { DISCUSSION_CASES } from "./shared-cases-discussion";
import { FIND_CASES } from "./shared-cases-find";
import { FRIEND_NOTES_CASES } from "./shared-cases-friend-notes";
import { FRIENDS_CASES } from "./shared-cases-friends";
import { GOALS_CASES } from "./shared-cases-goals";
import { KEEPSAKE_CASES } from "./shared-cases-keepsakes";
import { LENDING_CASES } from "./shared-cases-lending";
import { LIBRARY_CASES } from "./shared-cases-library";
import { LOOK_CASES } from "./shared-cases-looks";
import { NEWS_CASES } from "./shared-cases-news";
import { NOTIFICATION_CASES } from "./shared-cases-notifications";
import { NUMBERS_CASES } from "./shared-cases-numbers";
import { PAGE_CASES } from "./shared-cases-page";
import { PICTURE_CASES } from "./shared-cases-pictures";
import { PORTRAIT_CASES } from "./shared-cases-portrait";
import { PROFILE_CASES } from "./shared-cases-profile";
import { QUOTES_CASES } from "./shared-cases-quotes";
import { SHELVES_CASES } from "./shared-cases-shelves";
import { STATS_CASES } from "./shared-cases-stats";
import { THEME_CASES } from "./shared-cases-theme";
import { USAGE_CASES } from "./shared-cases-usage";
import { VOTE_CASES } from "./shared-cases-vote";
import { bookShelfLabel } from "./shelf-label";
import { HEARD_FROM } from "./signup-answers";
import { displayNameSchema, usernameSchema } from "./usernames";
import { counted, firstName, formatCount, listed, listedShort, possessive } from "./words";

type WordsQuestion =
  | { ask: "formatCount"; n: number }
  | { ask: "counted"; n: number; one: string; many?: string }
  | { ask: "firstName" | "possessive"; name: string }
  | { ask: "listed"; items: string[]; word: "and" | "or" }
  | { ask: "listedShort"; items: string[]; rest: "more" | "others" };

function words(q: WordsQuestion): string {
  switch (q.ask) {
    case "formatCount":
      return formatCount(q.n);
    case "counted":
      return counted(q.n, q.one, q.many);
    case "firstName":
      return firstName(q.name);
    case "possessive":
      return possessive(q.name);
    case "listed":
      return listed(q.items, q.word);
    case "listedShort":
      return listedShort(q.items, { rest: q.rest });
  }
}

const NAMES = ["Ana", "Leo", "Priya", "Sam", "Ines"];
/** No names, one, and so on up to five. */
const LISTS = [0, 1, 2, 3, 4, 5].map((n) => NAMES.slice(0, n));

type DaysQuestion =
  | { ask: "dayKey"; instant: string; zone: string }
  | { ask: "addDays"; day: string; days: number }
  | { ask: "daysBetween"; day: string; to: string }
  | { ask: "weekday" | "shortDay"; day: string };

/** Every answer as text, so one file can hold days and numbers. */
function days(q: DaysQuestion): string {
  switch (q.ask) {
    case "dayKey":
      return dayKey(q.instant, q.zone);
    case "addDays":
      return addDays(q.day, q.days);
    case "daysBetween":
      return String(daysBetween(q.day, q.to));
    case "weekday":
      return String(weekday(q.day));
    case "shortDay":
      return shortDay(q.day);
  }
}

interface LibraryBook {
  id: string;
  status: BookcaseStatus;
  updatedAt: string;
  finishedOn: string | null;
}

const book = (id: string, status: BookcaseStatus, updatedAt: string, finishedOn: string | null = null): LibraryBook => ({ id, status, updatedAt, finishedOn });

const LIBRARY: LibraryBook[] = [
  book("want-old", "want_to_read", "2026-01-02T10:00:00.000Z"),
  book("read-undated-new", "finished", "2026-12-20T10:00:00.000Z"),
  book("reading-old", "reading", "2026-12-01T08:00:00.000Z"),
  book("read-2025", "finished", "2026-12-24T10:00:00.000Z", "2025-06-01"),
  book("stopped", "did_not_finish", "2026-03-01T10:00:00.000Z", "2026-03-01"),
  book("reading-new", "reading", "2026-12-27T21:15:00.000Z"),
  book("read-same-day-older", "finished", "2026-11-02T09:00:00.000Z", "2026-11-02"),
  book("read-same-day-newer", "finished", "2026-11-03T09:00:00.000Z", "2026-11-02"),
  book("read-undated-old", "finished", "2024-05-05T10:00:00.000Z"),
  book("want-new", "want_to_read", "2026-12-26T10:00:00.000Z"),
];

/** Library as Android first shows it: by status, the latest first, no stacks. */
function library(books: readonly LibraryBook[]) {
  const entries: BookcaseEntry[] = books.map((b) => ({
    id: b.id,
    status: b.status,
    rating: null,
    finished_on: b.finishedOn,
    updated_at: b.updatedAt,
    book: { title: b.id, authors: [] },
  }));
  return arrangedSections(entries, { by: "status", order: "recent", stackSeries: false }).map(({ key, title, entries }) => ({ key, title, ids: entries.map((e) => e.id) }));
}

const allowed = (schema: typeof usernameSchema | typeof displayNameSchema | typeof emailSchema) => (text: string) => schema.safeParse(text).success;

interface SignInQuestion {
  status: number | null;
  code: string;
  text: string;
  action: AuthAction;
}

const ACTIONS: AuthAction[] = ["send-code", "verify-code", "password"];
const signIn = (status: number | null, code: string, text = "", actions = ACTIONS): SignInQuestion[] => actions.map((action) => ({ status, code, text, action }));

/** The ready-made themes, and five of somebody's own that are hard to read on or fill the cards. */
const THEMES: PageTheme[] = [
  ...PRESETS.map((p) => p.theme),
  { accent: "custom", accentColor: "#5b8def" },
  { backdrop: "custom", backdropColor: "#2f6f73" },
  // Middle gray: neither white nor black text reads easily on it.
  { backdrop: "custom", backdropColor: "#808080", accent: "custom", accentColor: "#808080" },
  { backdrop: "custom", backdropColor: "#ffff00", accent: "rose", cards: "accent" },
  { cards: "custom", cardColor: "#6b4a7a" },
  { backdrop: "custom", backdropColor: "#2f6f73", accent: "sky", font: "mono", cards: "plain" },
].map((own) => ({ ...DEFAULT_THEME, ...own }) as PageTheme);

function themeColors(theme: PageTheme) {
  const inMode = (mode: Mode) => {
    const plain = pagePlain(theme, mode);
    return { page: pageColors(theme, mode), bg: plain.bg, raised: plain.raised, card: cardFill(theme, mode), text: textTones(theme, mode), soft: softOn(plain.raised, "#5b8def", mode), shelf: { back: shelfBackColor(theme, mode), color: shelfColorBack(theme, mode), haze: shelfHaze(theme, mode) } };
  };
  const accent = resolveAccent(theme);
  return {
    customized: isCustomized(theme),
    washed: isWashed(theme),
    textMode: theme.backdropColor && textMode(theme.backdropColor),
    accent: accent && { night: accent.night, paper: accent.paper, page: accent.page },
    night: inMode("night"),
    paper: inMode("paper"),
    onPage: textTones(theme, "page"),
  };
}

/**
 * The rules Android shares with the website, as questions and answers. The website's own
 * functions answer, shared-cases.test.ts writes the answers to shared/cases, and the Android
 * app's tests have to give the same ones (android/rules, `replay`). So a rule is decided here
 * and can't drift there.
 *
 * After changing a function or adding a question: `npm run cases`, and commit both.
 */
export const SHARED_CASES: Record<string, SharedCases> = {
  percent: ask("src/domain/progress.ts", [0, 0.4, 0.5, 41.2, 44.6, 99.6, 99.999, 100, 120, -3], (place) => ({
    whole: wholePercent(place),
    text: percentText(place),
    reach: reachPercent(place),
    amount: amountPercent(place),
  })),

  words: ask<WordsQuestion, string>(
    "src/domain/words.ts",
    [
      ...[0, 1, 999, 1234, 1234567].map((n) => ({ ask: "formatCount", n }) as const),
      ...[0, 1, 2, 1234].map((n) => ({ ask: "counted", n, one: "book" }) as const),
      { ask: "counted", n: 1, one: "finish", many: "finishes" },
      { ask: "counted", n: 2, one: "finish", many: "finishes" },
      ...["Ana de la Cruz", " Ana ", "Ana", ""].map((name) => ({ ask: "firstName", name }) as const),
      ...["Ana", "James", "The Night Owls"].map((name) => ({ ask: "possessive", name }) as const),
      ...(["and", "or"] as const).flatMap((word) => LISTS.map((items) => ({ ask: "listed", items, word }) as const)),
      ...(["more", "others"] as const).flatMap((rest) => LISTS.map((items) => ({ ask: "listedShort", items, rest }) as const)),
    ],
    words,
  ),

  days: ask<DaysQuestion, string>(
    "src/domain/days.ts",
    [
      // One instant is two different days in two places.
      ...["America/New_York", "Asia/Tokyo", "UTC"].map((zone) => ({ ask: "dayKey", instant: "2026-12-24T03:30:00Z", zone }) as const),
      { ask: "dayKey", instant: "2026-12-24T03:30:00.123456+00:00", zone: "America/New_York" },
      // Either side of midnight in New York on the days its clocks change.
      { ask: "dayKey", instant: "2026-03-08T04:59:59Z", zone: "America/New_York" },
      { ask: "dayKey", instant: "2026-03-09T03:59:59Z", zone: "America/New_York" },
      { ask: "dayKey", instant: "2026-11-01T03:59:59Z", zone: "America/New_York" },
      { ask: "dayKey", instant: "2026-11-02T04:59:59Z", zone: "America/New_York" },
      { ask: "addDays", day: "2028-02-28", days: 1 },
      { ask: "addDays", day: "2028-02-29", days: 1 },
      { ask: "addDays", day: "2027-02-28", days: 1 },
      { ask: "addDays", day: "2027-01-01", days: -1 },
      { ask: "addDays", day: "2026-12-28", days: 7 },
      { ask: "daysBetween", day: "2028-02-28", to: "2028-03-01" },
      { ask: "daysBetween", day: "2027-01-02", to: "2026-12-30" },
      { ask: "daysBetween", day: "2026-03-07", to: "2026-03-09" },
      ...["2026-12-28", "2026-12-27", "2028-02-29"].map((day) => ({ ask: "weekday", day }) as const),
      ...["2026-12-24", "2026-05-01", "2028-02-29"].map((day) => ({ ask: "shortDay", day }) as const),
    ],
    days,
  ),

  library: ask("src/domain/arrangement.ts", [LIBRARY, [], LIBRARY.filter((b) => b.status === "want_to_read")], library),

  "shelf-label": ask(
    "src/domain/shelf-label.ts",
    [
      ...[0, 41.2, 99.6].map((percent) => ({ status: "reading", percent, rating: 7, author: "Ana Writer" })),
      { status: "finished", percent: 100, rating: 7, author: "Ana Writer" },
      { status: "finished", percent: 100, rating: null, author: "Ana Writer" },
      { status: "finished", percent: 100, rating: null, author: null },
      { status: "want_to_read", percent: 0, rating: null, author: "Ana Writer" },
      { status: "did_not_finish", percent: 30, rating: 2, author: "Ana Writer" },
    ],
    (b) => {
      const { second } = bookShelfLabel({ title: "A book", ...b });
      return {
        stars: second.kind === "stars" ? second.rating : null,
        progress: second.kind === "progress" ? percentText(second.percent) : null,
        text: second.kind === "text" ? second.text : null,
      };
    },
  ),

  stars: ask("src/domain/reviews.ts", [1, 2, 3, 4, 7, 10], formatStars),

  usernames: ask("src/domain/usernames.ts", ["ab", "ana", "a".repeat(24), "a".repeat(25), "Ana_1", "ana-1", "é_ana", " ana ", "an a", "", "ana.b"], allowed(usernameSchema)),

  "display-names": ask("src/domain/usernames.ts", ["", "   ", "A", "Ana de la Cruz", "é", "a".repeat(60), "a".repeat(61), ` ${"a".repeat(60)} `, "😀".repeat(31), "😀".repeat(60), "😀".repeat(61)], allowed(displayNameSchema)),

  emails: ask(
    "src/domain/auth.ts",
    ["ana@example.com", "ana+books@example.co.uk", "ana..b@example.com", ".ana@example.com", "ana.@example.com", "ana@example", "ana b@example.com", "a@b", "ana@example.c", "", "@example.com", "ana@-example.com", "o'neil@example.com", "ana@exam_ple.com"],
    allowed(emailSchema),
  ),

  "sign-in-words": ask(
    "src/domain/auth.ts",
    [
      ...signIn(null, "", "Failed to fetch"),
      ...signIn(0, "", ""),
      ...signIn(429, "over_request_rate_limit"),
      ...signIn(400, "over_email_send_rate_limit", "", ["send-code"]),
      ...signIn(400, "email_address_invalid", "", ["send-code"]),
      ...signIn(422, "validation_failed", "Unable to validate Email address", ["send-code"]),
      ...signIn(422, "validation_failed", "Something else", ["send-code"]),
      ...signIn(500, "unexpected_failure", "Error sending magic link email"),
      ...signIn(400, "invalid_credentials", "Invalid login credentials"),
    ],
    (q) => authErrorMessage({ status: q.status ?? undefined, code: q.code, message: q.text }, q.action),
  ),

  "heard-from": ask("src/domain/signup-answers.ts", ["choices"], () => HEARD_FROM.map(({ key, label }) => ({ key, label }))),

  "ready-pictures": ask("src/domain/profile-picture.ts", ["pictures", "colors"], (list) => (list === "pictures" ? [...PROFILE_PICTURES] : [...PICTURE_COLORS])),

  "starter-picture": ask(
    "src/domain/profile-picture.ts",
    [
      "00000000-0000-4000-8000-000000000001",
      "00000000-0000-4000-8000-000000000002",
      "3f2b8c1e-5d47-4a90-9e21-7c6d5b4a3f10",
      "3F2B8C1E-5D47-4A90-9E21-7C6D5B4A3F10",
      "a1b2c3d4-e5f6-4789-8abc-def012345678",
      "ffffffff-ffff-4fff-bfff-ffffffffffff",
      "7d9e1c52-0b3a-4e68-a7f4-1234567890ab",
      "c0ffee00-cafe-4bad-8bee-0123456789ab",
    ],
    starterPicture,
  ),

  "page-theme": ask(
    "src/domain/profile-space.ts",
    [
      {},
      { backdrop: "rain", accent: "sky", font: "sans", cards: "plain" },
      { backdrop: "custom", backdropColor: "#2F6F73", accent: "custom", accentColor: "5b8def", cards: "custom", cardColor: " #6b4a7a " },
      // Words only a newer version knows, and Custom without a color.
      { backdrop: "volcano", accent: "neon", font: "comic", cards: "glass" },
      { backdrop: "custom", accent: "custom", cards: "custom" },
      { backdrop: "custom", backdropColor: "#12345", accent: "custom", accentColor: "red", cards: "custom", cardColor: "#1234567" },
      // A color kept from before, with something else picked now.
      { backdrop: "night", backdropColor: "#2f6f73", accent: "lilac", accentColor: "#5b8def", cards: "match", cardColor: "#6b4a7a" },
    ],
    parseTheme,
  ),

  "app-theme": ask("src/domain/app-theme.ts", THEMES, themeColors),

  ...ACHIEVEMENTS_CASES,
  ...BOOK_CASES,
  ...BOOK_PEOPLE_CASES,
  ...FIND_CASES,
  ...LIBRARY_CASES,
  ...LOOK_CASES,
  ...SHELVES_CASES,
  ...STATS_CASES,
  ...THEME_CASES,
  ...NEWS_CASES,
  ...FRIEND_NOTES_CASES,
  ...BUDDY_READS_CASES,
  ...LENDING_CASES,
  ...FRIENDS_CASES,
  ...USAGE_CASES,
  ...NUMBERS_CASES,
  ...PICTURE_CASES,
  ...PAGE_CASES,
  ...BOOKPLATE_CASES,
  ...CLUBS_CASES,
  ...CLUB_TABS_CASES,
  ...NOTIFICATION_CASES,
  ...CHAT_CASES,
  ...CLUB_GOAL_CASES,
  ...COMPETITION_CASES,
  ...CLUB_LIBRARY_CASES,
  ...CLUB_LOOKS_CASES,
  ...CLUB_SHOWING_CASES,
  ...VOTE_CASES,
  ...DISCUSSION_CASES,
  ...CUSTOMIZE_CASES,
  ...PORTRAIT_CASES,
  ...PROFILE_CASES,
  ...QUOTES_CASES,
  ...GOALS_CASES,
  ...KEEPSAKE_CASES,
  ...ACCOUNT_CASES,
  ...ACTIVITY_CASES,
};

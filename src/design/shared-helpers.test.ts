import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * Small things each app has one shared way to do (see "Small helpers" in AGENTS.md). Each was
 * written again five to fifteen times before it was shared, and the copies had drifted apart: a
 * first name that was blank after a leading space, a date drawn one day off, a timeout that left
 * the request running. A new hand-written one fails here and is told what to use instead.
 */
const root = fileURLToPath(new URL("..", import.meta.url));

const iosRoot = fileURLToPath(new URL("../../ios/", import.meta.url));

function sources(dir: string, wanted: (name: string) => boolean): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path, wanted);
    return wanted(name) ? [path] : [];
  });
}

/** Comments may name the old way; only code counts. */
const code = (text: string) => text.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|\s)\/\/.*$/gm, "$1");

const read = (base: string, dir: string, wanted: (name: string) => boolean) =>
  sources(join(base, dir), wanted).map((path) => ({ name: path.slice(base.length), text: code(readFileSync(path, "utf8")) }));

const files = read(root, ".", (name) => /\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name));

/** The app, its widgets and its share sheet, without the screens only used for screenshots. */
const iosFiles = ["Aurora", "AuroraShare", "AuroraWidgets", "Shared"]
  .flatMap((dir) => read(iosRoot, dir, (name) => name.endsWith(".swift")))
  .filter((f) => !f.name.startsWith("Aurora/Debug/"));

type Rule = { what: string; handMade: RegExp; like: string; use: string; home: string[] };

const RULES: Rule[] = [
  {
    what: "a first name",
    handMade: /\.split\((?:" "|\/\\s\+?\/)\)(?:\[0\]|\.at\(0\))/,
    like: 'reader.display_name.split(" ")[0]',
    use: "firstName in src/domain/words.ts",
    home: ["domain/words.ts"],
  },
  {
    what: "a count with commas",
    handMade: /\.toLocaleString\(\)|new Intl\.NumberFormat\(/,
    like: 'pages.toLocaleString()',
    use: "formatCount or counted in src/domain/words.ts",
    home: ["domain/words.ts"],
  },
  {
    what: "a box to find one of your friends in",
    handMade: /placeholder="Search your friends"/,
    like: '<Input placeholder="Search your friends" />',
    use: "usePickFriend in src/components/pick-friend.tsx",
    home: ["components/pick-friend.tsx"],
  },
  {
    what: "a name over a @username",
    handMade: /text-xs text-ink-faint">\s*@\{/,
    like: '<span className="truncate text-xs text-ink-faint">@{person.username}</span>',
    use: "PersonName in src/components/person-name.tsx, or PersonRow",
    home: ["components/person-name.tsx"],
  },
  {
    what: "a row of Activity",
    handMade: /className="flex items-start gap-3 py-3 text-sm"/,
    like: '<li className="flex items-start gap-3 py-3 text-sm">',
    use: "FeedRow in src/components/feed-row.tsx",
    home: ["components/feed-row.tsx"],
  },
  {
    // The reader's language, or no time zone, draws one thing on the server and another in the browser.
    what: "a date in whatever language and time zone runs the code",
    handMade: /\.toLocale(?:Date|Time)String\((?:\)|undefined|\[\])/,
    like: 'at.toLocaleDateString(undefined, { month: "short" })',
    use: "formatDay or shortDay in src/domain/days.ts, with dayKey for a moment",
    home: [],
  },
  {
    what: "a race against a timer",
    handMade: /Promise\.race\(/,
    like: 'await Promise.race([lookup, late])',
    use: "inTime in src/domain/wait.ts, or a request's own timeout",
    home: ["domain/wait.ts"],
  },
  {
    what: "color math",
    handMade: /0\.2126|0\.7152/,
    like: '0.2126 * r + 0.7152 * g',
    use: "src/domain/color.ts",
    home: ["domain/color.ts"],
  },
  {
    what: "the ✕",
    handMade: /\bd="[Mm]\s*(\d+(?:\.\d+)?)[ ,]?\1\s*[lL]?\s*-?\d+(?:\.\d+)?[ ,]?-?\d+(?:\.\d+)?\s*M\s*\d+(?:\.\d+)?[ ,]\1\s*[lL]?\s*-?\d/,
    like: '<path d="M5 5l10 10M15 5 5 15" />',
    use: "Cross in src/components/ui/menu-icons.tsx",
    // Drawn in one set with its three neighbors.
    home: ["components/ui/menu-icons.tsx", "components/friend-actions.tsx"],
  },
  {
    what: "a line that says why something didn't work",
    handMade: /<p\s[^>]*role="alert"[^>]*\btext-sm\b/,
    like: '<p role="alert" className="mt-2 text-sm text-danger">',
    use: "ErrorText in src/components/ui/error-text.tsx (or Alert)",
    home: ["components/ui/error-text.tsx"],
  },
  {
    what: "a search for a book",
    handMade: /useCatalogSearch\("books"/,
    like: 'useCatalogSearch("books", q, { waitMs: 300 })',
    use: "useBookSearch in src/components/find-book.tsx, with BookBox, PickRow and SearchSays",
    // Top Results asks every catalog at once and mixes the answers.
    home: ["components/find-book.tsx", "app/(app)/search/top-results.tsx"],
  },
  {
    what: "what a search for a book says",
    handMade: /No books match\b|Book search isn/,
    like: '<p>No books match. Try fewer words.</p>',
    use: "SearchSays in src/components/find-book.tsx (or searchSays in src/domain/search.ts)",
    home: ["domain/search.ts"],
  },
  {
    what: "Google's credit",
    handMade: /powered by\{" "\}/,
    like: 'Some results powered by{" "}',
    use: "GoogleBooksCredit in src/components/find-book.tsx",
    home: ["components/find-book.tsx"],
  },
];

const IOS_RULES: Rule[] = [
  {
    what: "a first name",
    handMade: /\.split\((?:separator: " "|whereSeparator: \\\.isWhitespace)\)\.first\b(?!\()/,
    like: 'person.displayName.split(separator: " ").first.map(String.init)',
    use: "Words.firstName in ios/Shared/Words.swift",
    home: ["Shared/Words.swift"],
  },
  {
    what: "a count with commas",
    handMade: /\.formatted\(\.number(?:\)|\.locale\()/,
    like: "pages.formatted(.number)",
    use: "Words.formatCount or Words.counted in ios/Shared/Words.swift",
    // A club goal's "2.5 a month".
    home: ["Shared/Words.swift", "Aurora/Clubs/ClubGoal.swift"],
  },
  {
    what: "a date or a timestamp",
    handMade: /DateFormatter\(\)/,
    like: "let f = ISO8601DateFormatter()",
    use: "DateFormatting or Timestamp in ios/Shared/DateFormatting.swift",
    // The widget looks a saved log up again by its time in whole seconds; the curl timing log is
    // for developers.
    home: ["Shared/DateFormatting.swift", "Shared/WidgetServer.swift", "Aurora/Reader/Curl/CurlTiming.swift"],
  },
  {
    what: "color math",
    handMade: /0\.2126|0\.7152/,
    like: "0.2126 * r + 0.7152 * g",
    use: "ColorMath in ios/Shared/ColorMath.swift",
    home: ["Shared/ColorMath.swift"],
  },
  {
    what: "a tap the reader feels",
    handMade: /UI(?:Impact|Selection|Notification)FeedbackGenerator\(/,
    like: "UISelectionFeedbackGenerator().selectionChanged()",
    use: "Haptics in ios/Aurora/Shelf/BookMenu.swift",
    home: ["Aurora/Shelf/BookMenu.swift"],
  },
  {
    what: "a box to search in",
    handMade: /TextField\(\s*"(?:Search|Find) /,
    like: 'TextField("Search your library", text: $query)',
    use: "SearchField in ios/Aurora/Design/SearchField.swift",
    // Part of a bar, and Audible's box, which also takes a link.
    home: ["Aurora/Reader/ReaderSearch.swift", "Aurora/Shelf/ChaptersPanel.swift"],
  },
  {
    what: "a search for a book",
    handMade: /\.searchBooks\(/,
    like: "books = try await api.searchBooks(words, suggest: true)",
    use: "BookFinder in ios/Aurora/Search/FindBook.swift, with SearchField, PickRow and FinderSays",
    home: [],
  },
  {
    what: "what a search for a book says",
    handMade: /No books match\b|Book search isn/,
    like: 'Text("No books match. Try fewer words.")',
    use: "FinderSays in ios/Aurora/Search/FindBook.swift (or SearchMatch.says)",
    home: ["Aurora/Domain/SearchMatch.swift"],
  },
];

for (const [app, rules, texts] of [["the website", RULES, files], ["the iPhone app", IOS_RULES, iosFiles]] as const) {
  describe(`small things with one shared way to do them, in ${app}`, () => {
    for (const rule of rules) {
      it(`${rule.what} comes from ${rule.use}`, () => {
        const again = texts.filter((f) => !rule.home.includes(f.name) && rule.handMade.test(f.text)).map((f) => f.name);
        expect(again, `use ${rule.use}`).toEqual([]);
      });
    }

    it("finds what it looks for, so a rule can't quietly stop working", () => {
      for (const rule of rules) expect(rule.like, rule.what).toMatch(rule.handMade);
    });
  });
}

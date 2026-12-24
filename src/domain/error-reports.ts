import { layoutForWidth, screenName, type ScreenName, type UsageLayout } from "./usage-stats";

/**
 * Error reports (Sentry), website half. The iPhone app's half is
 * ios/Aurora/Services/CrashReports.swift.
 *
 * A report is built here from a fixed set of parts, instead of letting a tool collect what it
 * can see and scrubbing it afterwards: the kind of error, where in our code it happened, which
 * screen, and which version. An error's own message can quote anything (a title, a name, a
 * file, what someone typed), so it is never sent: `knownMessage` swaps it for a sentence from
 * the list below, or leaves it out. Nothing in a report says who hit the error.
 */

/** Where the website's reports go. Not a secret: it can only add reports, never read them. */
export const SENTRY_WEB_DSN = "https://e6ea68bbf6fa53b2dcf0348d6373b348@o4512658282381312.ingest.us.sentry.io/4512658302173184";

/** The most reports one open page, or one server, sends before it goes quiet. The free plan holds 5,000 a month. */
export const REPORTS_PER_PAGE = 5;
export const REPORTS_PER_SERVER = 50;

// ---------------------------------------------------------------------------
// Messages: only sentences from this list
// ---------------------------------------------------------------------------

/** What the browser or Node says, and the fixed sentence sent in its place. First match wins. */
const KNOWN_MESSAGES: readonly (readonly [RegExp, string])[] = [
  [/Cannot (?:read|set) propert|(?:undefined|null) is not an object|can't access property|is (?:undefined|null)$/, "Read something from an empty value"],
  [/is not a function/, "Called something that is not a function"],
  [/is not iterable|not iterable/, "Looped over something that is not a list"],
  [/is not defined$|Can't find variable/, "Used a name that does not exist"],
  [/Maximum call stack|too much recursion/, "Ran out of stack"],
  [/Invalid array length|out of memory|Array buffer allocation/i, "Ran out of memory"],
  [/Hydration failed|hydrat/i, "The page did not match what the server sent"],
  [/Failed to load chunk|Loading (?:CSS )?chunk|dynamically imported module|Importing a module script failed/, "A piece of the app did not load"],
  [/not valid JSON|Unexpected (?:token|end of JSON|EOF)|JSON\.parse|JSON Parse error/, "Got an answer that is not JSON"],
  [/Invalid time value|Invalid date|Invalid time zone/i, "Got a date that is not a date"],
  [/(?:removeChild|insertBefore)|not a child of this node/, "Something else changed the page"],
  [/QuotaExceeded|exceeded the quota/i, "The browser's storage is full"],
  [/timed? ?out|timeout/i, "Took too long"],
  [/fetch failed|ECONNREFUSED|ECONNRESET|ENOTFOUND|socket hang up/, "Could not reach another server"],
  [/permission denied for|row-level security/, "The database refused"],
];

/** The sentence for an error's message, or null when it isn't one we know. Never the message itself. */
export function knownMessage(message: string): string | null {
  // React's production errors carry a number and, after it, text from the page.
  const react = /Minified React error #(\d{1,4})\b/.exec(message);
  if (react) return `React error ${react[1]}`;
  return KNOWN_MESSAGES.find(([pattern]) => pattern.test(message))?.[1] ?? null;
}

// ---------------------------------------------------------------------------
// Errors that aren't faults
// ---------------------------------------------------------------------------

/**
 * True for things that end up where errors do but that nobody needs to fix: Next.js's own
 * redirects and not-founds, a request the reader walked away from, a lost connection, and a
 * tab left open across a release.
 */
export function isNotAFault(error: unknown): boolean {
  const { name, message, digest } = parts(error);
  if (digest.startsWith("NEXT_") || digest === "BAILOUT_TO_CLIENT_SIDE_RENDERING" || digest === "DYNAMIC_SERVER_USAGE") return true;
  if (name === "AbortError" || name === "ResponseAborted") return true;
  return /^(?:aborted|Failed to fetch|Load failed|NetworkError when|The network connection was lost|cancelled|canceled)|Failed to find Server Action|ResizeObserver loop/.test(message); // spelling-ok
}

const text = (value: unknown) => (typeof value === "string" ? value : typeof value === "number" ? String(value) : "");

function parts(error: unknown) {
  const e = (typeof error === "object" && error !== null ? error : {}) as Record<string, unknown>;
  const cause = (typeof e.cause === "object" && e.cause !== null ? e.cause : {}) as Record<string, unknown>;
  return {
    name: text(e.name),
    message: text(e.message),
    stack: text(e.stack),
    digest: text(e.digest),
    code: text(e.code) || text(cause.code),
  };
}

/** The number Next.js gives an error on the server, which is also what the reader's error page shows. */
export function errorDigest(error: unknown): string | null {
  const { digest } = parts(error);
  return /^\d{1,20}$/.test(digest) ? digest : null;
}

// ---------------------------------------------------------------------------
// Where in the code
// ---------------------------------------------------------------------------

export interface Frame {
  /** The file as the browser or Node names it. Not sent as it is: see `browserFrame` and `serverFrame`. */
  file: string;
  line: number;
  column: number;
  fn: string | null;
}

const MAX_FRAMES = 40;

/** Reads an error's stack: Chrome and Node write "at fn (file:1:2)", Safari and Firefox "fn@file:1:2". Newest first. */
export function parseStack(stack: string): Frame[] {
  const frames: Frame[] = [];
  for (const raw of stack.split("\n")) {
    const line = raw.trim();
    const v8 = /^at (?:(.*?) \()?((?:[a-z-]+:\/\/|\/|node:|[A-Za-z]:\\|\.next\/).*?):(\d+):(\d+)\)?$/.exec(line);
    const other = v8 ? null : /^(.*?)@(.+?):(\d+):(\d+)$/.exec(line);
    const match = v8 ?? other;
    if (!match) continue;
    frames.push({ file: match[2], line: Number(match[3]), column: Number(match[4]), fn: functionName(match[1]) });
    if (frames.length === MAX_FRAMES) break;
  }
  return frames;
}

/** A name as written in code, or null: spaces and punctuation mean it isn't one. */
function functionName(name: string | undefined): string | null {
  const plain = (name ?? "").replace(/^(?:async |new )+/, "").replace(/ \[as [^\]]*\]$/, "");
  return /^[\w$.#<>/]{1,80}$/.test(plain) ? plain : null;
}

/**
 * One line of the trace as it is sent. `path` is a file of ours. Anything else (a page's own
 * address, a browser extension, a file on a disk) becomes "elsewhere", because an address can
 * hold a username or a search.
 */
export interface SentFrame {
  filename: string;
  abs_path?: string;
  function?: string;
  lineno?: number;
  colno?: number;
  in_app: boolean;
}

const ELSEWHERE: SentFrame = { filename: "elsewhere", in_app: false };

const SCRIPT = /^\/_next\/static\/[\w./~-]+\.js$/;

/** A browser frame: kept only when it is one of this site's own script files. */
export function browserFrame(frame: Frame, origin: string): SentFrame {
  let url: URL;
  try {
    url = new URL(frame.file);
  } catch {
    return ELSEWHERE;
  }
  if (url.origin !== origin || !SCRIPT.test(url.pathname)) return ELSEWHERE;
  return {
    filename: url.pathname,
    // Sentry reads the script and its source map from here to name the real file and line.
    abs_path: `${origin}${url.pathname}`,
    ...(frame.fn ? { function: frame.fn } : {}),
    lineno: frame.line,
    colno: frame.column,
    in_app: true,
  };
}

/** A server frame: kept when it is our code, a package, or Node itself. */
export function serverFrame(frame: Frame): SentFrame {
  const file = frame.file.replace(/^file:\/\//, "").replaceAll("\\", "/");
  const path = /(?:^|\/)((?:src|node_modules|\.next\/server)\/[\w./@~()[\]+-]+)$/.exec(file)?.[1] ?? (/^node:[\w/]+$/.test(file) ? file : null);
  if (!path) return ELSEWHERE;
  return {
    filename: path,
    ...(frame.fn ? { function: frame.fn } : {}),
    lineno: frame.line,
    colno: frame.column,
    in_app: path.startsWith("src/"),
  };
}

// ---------------------------------------------------------------------------
// The report
// ---------------------------------------------------------------------------

/** Everything a report can hold. Adding a part here means updating the privacy policy too. */
export interface ErrorReport {
  event_id: string;
  timestamp: number;
  platform: "javascript" | "node";
  level: "error";
  environment: string;
  release?: string;
  /** The screen (browser) or the route's pattern, like "/books/[bookId]" (server). Never the address itself. */
  transaction: string;
  tags: Partial<Record<"screen" | "layout" | "route_type" | "code" | "digest", string>>;
  exception: { values: [{ type: string; value: string; mechanism: { type: string; handled: boolean }; stacktrace?: { frames: SentFrame[] } }] };
  /** Which browser, from a fixed list, and its main version: some faults are only in Safari. Browser reports only. */
  contexts?: { browser: { name: string; version: string } };
  /** Always empty: it stops Sentry from working out a city from the connection (see `report`). */
  user: { geo: Record<string, never> };
  sdk: { name: string; version: string; settings: { infer_ip: "never" } };
}

export interface ReportSettings {
  /** "production", or "test" for a build made to try reports out. Empty sends nothing. */
  environment: string;
  /** The commit the site was built from. */
  commit: string;
}

/** This build's settings (next.config.ts puts both in, for the browser and the server alike). */
export function reportSettings(): ReportSettings {
  return { environment: process.env.AURORA_ERROR_REPORTS ?? "", commit: process.env.AURORA_WEB_BUILD ?? "" };
}

function report(
  error: unknown,
  settings: ReportSettings,
  own: Pick<ErrorReport, "platform" | "transaction" | "tags" | "contexts"> & { frames: SentFrame[]; mechanism: string; handled: boolean },
): ErrorReport {
  const { name, message, code } = parts(error);
  return {
    event_id: crypto.randomUUID().replaceAll("-", ""),
    timestamp: Date.now() / 1000,
    platform: own.platform,
    level: "error",
    environment: settings.environment,
    ...(/^[0-9a-f]{7,40}$/.test(settings.commit) ? { release: `bookworms-web@${settings.commit}` } : {}),
    transaction: own.transaction,
    // Codes are fixed words from Postgres, Supabase and Node ("23505", "PGRST116", "ECONNRESET").
    tags: { ...own.tags, ...(/^(?=.*\d)[0-9A-Z]{5,10}$|^E[A-Z]{3,20}$|^UND_ERR_[A-Z_]{3,30}$/.test(code) ? { code } : {}) },
    exception: {
      values: [
        {
          type: /^[A-Za-z]{1,40}$/.test(name) ? name : "Error",
          value: knownMessage(message) ?? "(message left out)",
          mechanism: { type: own.mechanism, handled: own.handled },
          // Sentry wants the oldest call first.
          ...(own.frames.length ? { stacktrace: { frames: [...own.frames].reverse() } } : {}),
        },
      ],
    },
    ...(own.contexts ? { contexts: own.contexts } : {}),
    // An empty place, sent as one: without it Sentry looks up the city and country of the
    // connection, even when told not to keep its IP address (tried 2026-12-24).
    user: { geo: {} },
    // "never": Sentry otherwise takes a browser's IP address from the connection and keeps it.
    sdk: { name: "bookworms.web", version: "1.0.0", settings: { infer_ip: "never" } },
  };
}

/** In this order: Edge and Opera also call themselves Chrome, and all of them Safari. */
const BROWSERS: [string, RegExp][] = [
  ["Edge", /\bEdg(?:e|A|iOS)?\/(\d{1,4})/],
  ["Opera", /\bOPR\/(\d{1,4})/],
  ["Firefox", /\b(?:Firefox|FxiOS)\/(\d{1,4})/],
  ["Chrome", /\b(?:Chrome|CriOS)\/(\d{1,4})/],
  ["Safari", /\bVersion\/(\d{1,4})\S* (?:Mobile\/\S+ )?Safari\//],
];

/** The browser's name and main version. The rest of what it says about itself stays behind. */
export function browserOf(userAgent: string): { name: string; version: string } | null {
  for (const [name, pattern] of BROWSERS) {
    const version = pattern.exec(userAgent)?.[1];
    if (version) return { name, version };
  }
  return null;
}

/**
 * A report from the browser, or null when there's nothing of ours to fix: not a fault, already
 * reported by the server (it has a digest), or no line of the trace is this site's script
 * (a browser extension, or a script something else put in the page).
 */
export function browserReport(
  error: unknown,
  page: { origin: string; pathname: string; width: number; handled: boolean; userAgent: string },
  settings: ReportSettings,
): ErrorReport | null {
  if (isNotAFault(error) || errorDigest(error)) return null;
  const frames = parseStack(parts(error).stack).map((frame) => browserFrame(frame, page.origin));
  if (!frames.some((frame) => frame.in_app)) return null;
  const screen: ScreenName = screenName(page.pathname);
  const layout: UsageLayout = layoutForWidth(page.width);
  const browser = browserOf(page.userAgent);
  return report(error, settings, {
    platform: "javascript",
    transaction: screen,
    tags: { screen, layout },
    ...(browser ? { contexts: { browser } } : {}),
    frames,
    mechanism: page.handled ? "error-page" : "uncaught",
    handled: page.handled,
  });
}

const ROUTE_TYPES = ["render", "route", "action", "proxy"];

/** A report from the server. `frames` are already matched to the source, where they could be. */
export function serverReport(
  error: unknown,
  request: { routePath: string; routeType: string },
  frames: Frame[],
  settings: ReportSettings,
): ErrorReport | null {
  if (isNotAFault(error)) return null;
  const digest = errorDigest(error);
  // The proxy runs before a route is picked, so what it calls a route is the address itself.
  const pattern = request.routeType !== "proxy" && /^[\w./()[\]@-]{1,200}$/.test(request.routePath) ? request.routePath : "proxy";
  return report(error, settings, {
    platform: "node",
    transaction: pattern,
    tags: { route_type: ROUTE_TYPES.includes(request.routeType) ? request.routeType : "other", ...(digest ? { digest } : {}) },
    frames: frames.map(serverFrame),
    mechanism: "request",
    handled: false,
  });
}

/** What makes two reports the same fault, so one page or server sends it once. */
export function reportKey(sent: ErrorReport): string {
  const [exception] = sent.exception.values;
  const last = exception.stacktrace?.frames.findLast((frame) => frame.in_app) ?? exception.stacktrace?.frames.at(-1);
  return [sent.transaction, exception.type, exception.value, sent.tags.code, last?.filename, last?.lineno, last?.colno].join("|");
}

/** Lets each fault through once, up to a limit. */
export function reportGate(limit: number) {
  const seen = new Set<string>();
  return (sent: ErrorReport): boolean => {
    const key = reportKey(sent);
    if (seen.has(key) || seen.size >= limit) return false;
    seen.add(key);
    return true;
  };
}

/** The request that delivers a report: an address and a body, in Sentry's envelope format. */
export function envelope(sent: ErrorReport, dsn = SENTRY_WEB_DSN): { url: string; body: string } {
  const { origin, username, pathname } = new URL(dsn);
  const body = [{ event_id: sent.event_id, sent_at: new Date().toISOString() }, { type: "event" }, sent].map((part) => JSON.stringify(part)).join("\n");
  return { url: `${origin}/api${pathname}/envelope/?sentry_version=7&sentry_key=${username}&sentry_client=bookworms.web%2F1.0.0`, body };
}

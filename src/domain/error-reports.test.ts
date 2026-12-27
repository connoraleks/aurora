import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  browserOf,
  browserReport,
  envelope,
  errorDigest,
  isNotAFault,
  knownMessage,
  parseStack,
  reportGate,
  serverReport,
  type ErrorReport,
} from "./error-reports";
import { SCREENS } from "./usage-stats";

const live = { environment: "production", commit: "0123abc" };
const safari = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.1 Mobile/15E148 Safari/604.1";
const page = { origin: "https://bookworms.live", pathname: "/people/dana_reads", width: 390, handled: false, userAgent: safari };

function thrown(message: string, stack: string[], extra: object = {}): Error {
  return Object.assign(new TypeError(message), { stack: [`TypeError: ${message}`, ...stack].join("\n") }, extra);
}

const ours = "    at rt (https://bookworms.live/_next/static/chunks/0a1b2c.js?dpl=dpl_9:1:6528)";

describe("what a report says", () => {
  it("never carries the error's own words, an address, or who hit it", () => {
    const secrets = ["The Night Circus", "dana_reads", "dana@example.com", "my-novel.epub", "q=secret"];
    const error = thrown(
      `Couldn't open "The Night Circus" (my-novel.epub) for dana@example.com`,
      [
        ours,
        "    at onClick (https://bookworms.live/people/dana_reads?q=secret:12:3)",
        "    at The Night Circus (https://bookworms.live/_next/static/chunks/0a1b2c.js:1:20)",
        "    at chrome-extension://abc/dana_reads.js:1:1",
      ],
      { details: "Key (email)=(dana@example.com)", hint: "The Night Circus", code: "The Night Circus", cause: new Error("dana@example.com") },
    );
    const fromBrowser = envelope(browserReport(error, page, live)!).body;
    const fromServer = envelope(serverReport(error, { routePath: "/people/dana_reads", routeType: "proxy" }, parseStack(error.stack!), live)!).body;
    for (const secret of secrets) {
      expect(fromBrowser).not.toContain(secret);
      expect(fromServer).not.toContain(secret);
    }
    expect(fromBrowser).toContain("(message left out)");
  });

  it("says what broke, where, on which screen and version", () => {
    const report = browserReport(thrown("Cannot read properties of undefined (reading 'Dune')", [ours]), page, live)!;
    expect(report).toEqual({
      event_id: expect.stringMatching(/^[0-9a-f]{32}$/),
      timestamp: expect.any(Number),
      platform: "javascript",
      level: "error",
      environment: "production",
      release: "bookworms-web@0123abc",
      transaction: "Profile",
      tags: { screen: "Profile", layout: "phone" },
      exception: {
        values: [
          {
            type: "TypeError",
            value: "Read something from an empty value",
            mechanism: { type: "uncaught", handled: false },
            stacktrace: {
              frames: [
                {
                  filename: "/_next/static/chunks/0a1b2c.js",
                  abs_path: "https://bookworms.live/_next/static/chunks/0a1b2c.js",
                  function: "rt",
                  lineno: 1,
                  colno: 6528,
                  in_app: true,
                },
              ],
            },
          },
        ],
      },
      contexts: { browser: { name: "Safari", version: "27" } },
      user: { geo: {} },
      sdk: { name: "bookworms.web", version: "1.0.0", settings: { infer_ip: "never" } },
    } satisfies ErrorReport);
    expect(SCREENS).toContain(report.transaction);
  });

  it("says which browser it was, by a name from the list and nothing else", () => {
    const chrome = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36";
    expect(browserOf(chrome)).toEqual({ name: "Chrome", version: "143" });
    expect(browserOf(`${chrome} Edg/143.0.0.0`)).toEqual({ name: "Edge", version: "143" });
    expect(browserOf(safari.replace("Version/27.1", "CriOS/143.0.7499.38"))).toEqual({ name: "Chrome", version: "143" });
    expect(browserOf("Mozilla/5.0 (X11; Linux x86_64; rv:146.0) Gecko/20100101 Firefox/146.0")).toEqual({ name: "Firefox", version: "146" });
    expect(browserOf("The Night Circus/1.0")).toBeNull();
  });

  it("names a server route by its pattern and points at the source", () => {
    const frames = [
      { file: "src/lib/data.ts", line: 40, column: 3, fn: "getBook" },
      { file: "/var/task/node_modules/next/dist/server/render.js", line: 1, column: 2, fn: null },
      { file: "/Users/dana/secret.js", line: 1, column: 2, fn: null },
    ];
    const report = serverReport(
      thrown("permission denied for table books", [], { code: "42501", digest: "123456" }),
      { routePath: "/(app)/books/[bookId]/page", routeType: "render" },
      frames,
      live,
    )!;
    expect(report.transaction).toBe("/(app)/books/[bookId]/page");
    expect(report.tags).toEqual({ route_type: "render", code: "42501", digest: "123456" });
    expect(report.exception.values[0].value).toBe("The database refused");
    // Oldest call first, the way Sentry reads them.
    expect(report.exception.values[0].stacktrace!.frames.map((f) => [f.filename, f.in_app])).toEqual([
      ["elsewhere", false],
      ["node_modules/next/dist/server/render.js", false],
      ["src/lib/data.ts", true],
    ]);
  });

  it("sends a known message as a fixed sentence and any other not at all", () => {
    expect(knownMessage("undefined is not an object (evaluating 'e.title')")).toBe("Read something from an empty value");
    expect(knownMessage("Minified React error #418; visit https://react.dev/errors/418?args[]=The%20Night%20Circus")).toBe("React error 418");
    expect(knownMessage("Failed to load chunk /_next/static/chunks/a.js from module 12")).toBe("A piece of the app did not load");
    expect(knownMessage("The Night Circus")).toBeNull();
  });
});

describe("what gets reported", () => {
  it("leaves out redirects, walked-away requests, lost connections and old tabs", () => {
    for (const error of [
      Object.assign(new Error("NEXT_REDIRECT"), { digest: "NEXT_REDIRECT;push;/home;307;" }),
      Object.assign(new Error("x"), { digest: "NEXT_HTTP_ERROR_FALLBACK;404" }),
      new DOMException("The user aborted a request.", "AbortError"),
      new TypeError("Failed to fetch"),
      new TypeError("Load failed"),
      new Error('Failed to find Server Action "abc". This request might be from an older or newer deployment.'),
    ]) {
      expect(isNotAFault(error), String(error)).toBe(true);
    }
    expect(isNotAFault(new TypeError("x is not a function"))).toBe(false);
  });

  it("leaves out errors the server already reported, and errors that aren't from our scripts", () => {
    expect(browserReport(thrown("x", [ours], { digest: "42" }), page, live)).toBeNull();
    expect(errorDigest({ digest: "42" })).toBe("42");
    expect(browserReport(thrown("x", ["    at https://bookworms.live/home:3:1"]), page, live)).toBeNull();
    expect(browserReport(thrown("x", ["    at a (chrome-extension://abc/content.js:3:1)"]), page, live)).toBeNull();
    expect(browserReport("just a string", page, live)).toBeNull();
    expect(browserReport(null, page, live)).toBeNull();
  });

  it("sends each fault once, up to a limit", () => {
    const gate = reportGate(2);
    const at = (column: number) => browserReport(thrown("x", [ours.replace("6528", String(column))]), page, live)!;
    expect([gate(at(1)), gate(at(1)), gate(at(2)), gate(at(3))]).toEqual([true, false, true, false]);
  });

  it("reads Safari's and Firefox's traces too", () => {
    expect(parseStack("rt@https://bookworms.live/_next/static/chunks/a.js:1:20\n@https://bookworms.live/_next/static/chunks/b.js:2:3\n[native code]")).toEqual([
      { file: "https://bookworms.live/_next/static/chunks/a.js", line: 1, column: 20, fn: "rt" },
      { file: "https://bookworms.live/_next/static/chunks/b.js", line: 2, column: 3, fn: null },
    ]);
  });
});

describe("how it is sent", () => {
  it("saves nothing in the browser and obeys the usage-stats switch", () => {
    for (const file of ["src/lib/browser-error-reports.ts", "src/lib/report-error.ts", "src/instrumentation-client.ts"]) {
      expect(readFileSync(file, "utf8"), file).not.toMatch(/localStorage|sessionStorage|document\.cookie\s*=/);
    }
    for (const file of ["src/lib/browser-error-reports.ts", "src/lib/server-error-reports.ts"]) {
      expect(readFileSync(file, "utf8"), file).toMatch(/if \(!settings\.environment \|\| (?:switchedOff|usageOffIn)\(/);
    }
  });

  it("goes to one address, with no other way to send", () => {
    // A second sender would be one more place to keep private: everything goes through `envelope`.
    const senders = readdirSync("src", { recursive: true, encoding: "utf8" }).filter(
      (name) => /\.tsx?$/.test(name) && !name.includes(".test.") && /sentry\.io|@sentry\//.test(readFileSync(join("src", name), "utf8")),
    );
    expect(senders).toEqual(["domain/error-reports.ts"]);
  });
});

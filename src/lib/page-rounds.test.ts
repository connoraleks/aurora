import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { preload } from "./preload";

/**
 * Keeps three pages from sliding back to asking the database one round after another
 * (speed audit 2026-12-24: Social and profiles took four rounds, the book page three).
 * A round costs about 130 ms on the live site, so the order the reads start in matters more
 * than how many there are. These checks read the pages' source: what each page needs first,
 * and that everything else starts before the page waits on it.
 */
const read = (path: string) => readFileSync(path, "utf8");
const before = (source: string, first: string, then: string) => {
  const a = source.indexOf(first);
  const b = source.indexOf(then);
  return a >= 0 && b >= 0 && a < b;
};

describe("pages ask the database side by side", () => {
  it("Social starts what doesn't depend on your friends before it waits for the friends list", () => {
    const page = read("src/app/(app)/friends/page.tsx");
    for (const loader of ["getFriendInbox()", "getMyProfile()", "getCheerHistory()", "getLeague()", "getMyDuels()"]) {
      expect(before(page, loader, "await getFriendsOverview()"), loader).toBe(true);
    }
  });

  it("friend activity, reading now and cheers bring the reader's cover art in the same query", () => {
    const data = read("src/lib/data.ts");
    const body = (name: string) => data.slice(data.indexOf(`async function ${name}(`)).split("\n}\n")[0];
    for (const name of ["getFriendActivity", "getReadingNow", "cheersReceived", "getAchievementFeed"]) {
      // One request each: no second query for covers or for people the caller already has.
      expect(body(name).match(/\.(from|rpc)\(/g), name).toHaveLength(1);
    }
  });

  it("a profile starts its guestbook and quotes beside the page's own reads", () => {
    const page = read("src/app/(app)/people/[username]/page.tsx");
    expect(before(page, "await Promise.all([findPerson(username)", "getGuestbook(found.id)")).toBe(true);
    for (const started of ["getGuestbook(found.id)", "getReaderQuotes(found.id"]) {
      expect(before(page, started, "await Promise.all([getPerson(username), getProfileSpace(found.id)"), started).toBe(true);
    }
    // The sections read what the page started; they don't ask again a round later.
    expect(page.match(/getGuestbook\(/g)).toHaveLength(1);
    expect(page.match(/getReaderQuotes\(/g)).toHaveLength(1);
  });

  it("the book page starts its cards' reads with its own", () => {
    const page = read("src/app/(app)/books/[bookId]/page.tsx");
    // Both sit in the page's first group of reads, so they start with it.
    const first = page.slice(page.indexOf("await Promise.all(["), page.indexOf("if (!page) notFound()"));
    expect(first).toContain("preloadBookSections(bookId)");
    expect(first).toContain("preload(getBookFriendNotes(bookId))");
    // Every read a card in sections.tsx waits on is one the preload starts.
    const sections = read("src/app/(app)/books/[bookId]/sections.tsx");
    const started = sections.slice(sections.indexOf("export function preloadBookSections"), sections.indexOf("export async function"));
    const awaited = [...sections.matchAll(/await (getBook\w+)\(/g)].map((m) => m[1]);
    expect(awaited.length).toBeGreaterThan(0);
    for (const loader of new Set(awaited)) expect(started, loader).toContain(`${loader}(bookId)`);
  });
});

describe("preload", () => {
  it("leaves a failure for the code that reads the result", async () => {
    const failing = Promise.reject(new Error("no answer"));
    preload(failing, Promise.resolve(1));
    await expect(failing).rejects.toThrow("no answer");
  });
});

import { beforeEach, describe, expect, it, vi } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { AwardYear } from "@/domain/awards";

/**
 * Discover's rows from the database to the card, with a stand-in database that filters the way
 * Postgres would. The books are the live catalog's: none of their titles say a series number.
 */
vi.mock("server-only", () => ({}));
vi.mock("@/lib/picks", () => ({ loadPicks: async () => null, schedulePicks: () => {}, weeklyPicksOn: async () => false }));
vi.mock("next/cache", () => ({ unstable_cache: (work: unknown) => work }));
/** A short list in place of the real ones, for the award rows; empty for every other test. */
let honored: AwardYear[] = [];
vi.mock("@/lib/award-lists", () => ({
  awardList: (award: string, category: string) => (award === "pulitzer" && category === "fiction" ? honored : []),
}));

type Row = Record<string, unknown>;
const dcc = ["Dungeon Crawler Carl", "Carl’s Doomsday Scenario", "The Dungeon Anarchist’s Cookbook", "The Gate of the Feral Gods", "The Butcher’s Masquerade", "The Eye of the Bedlam Bride", "This Inevitable Ruin"];
const bookRow = (title: string, series: string | null, position: number | null, author: string): Row => ({
  id: `id-${title}`, title, authors: [author], cover_url: "c", page_count: 400, isbn13: null, open_library_id: null, subjects: ["fantasy"],
  subjects_checked_at: "2026-01-01", series_name: series, series_position: position, series_count: null, comic_kind: null,
});
const books: Row[] = [
  ...dcc.map((t, i) => bookRow(t, "Dungeon Crawler Carl", i + 1, "Matt Dinniman")),
  bookRow("Harry Potter Boxed Set, Books 1-5", "Harry Potter", 1, "J.K. Rowling"),
  bookRow("Harry Potter and the Sorcerer's Stone", "Harry Potter", 1, "J.K. Rowling"),
  bookRow("Harry Potter and the Goblet of Fire", "Harry Potter", 4, "J. K. Rowling"),
  bookRow("Golden Son", "Red Rising Saga", 2, "Pierce Brown"),
  bookRow("Red Rising", "Red Rising", 1, "Pierce Brown"),
];
const find = (title: string) => books.find((b) => b.title === title)!;

let mine: Row[] = [];
let loved: string[] = [];
let dismissed: Row[] = [];

function database(): SupabaseClient {
  const query = (table: string) => {
    let rows: Row[] = table === "books" ? books : table === "user_books" ? mine : table === "discovery_dismissals" ? dismissed : [];
    const keep = (test: (r: Row) => boolean) => ((rows = rows.filter(test)), q);
    const q: Record<string, unknown> = {
      select: () => q, order: () => q, limit: () => q,
      eq: (c: string, v: unknown) => (table === "books" ? keep((r) => r[c] === v) : q),
      in: (c: string, v: unknown[]) => keep((r) => v.includes(r[c])),
      not: (c: string) => keep((r) => r[c] !== null),
      gte: (c: string, v: number) => keep((r) => Number(r[c]) >= v),
      lt: (c: string, v: number) => keep((r) => Number(r[c]) < v),
      ilike: (c: string, v: string) => keep((r) => new RegExp(`^${v.replace(/%/g, ".*").replace(/_/g, ".")}$`, "i").test(String(r[c] ?? ""))),
      maybeSingle: async () => ({ data: null, error: null }),
      then: (done: (r: unknown) => unknown) => Promise.resolve({ data: rows, error: null }).then(done),
    };
    return q;
  };
  return {
    from: query,
    rpc: (name: string) =>
      Promise.resolve({
        error: null,
        data: name !== "friends_loved" ? [] : loved.map((t) => ({
          ...find(t), book_id: find(t).id, match_key: `tx:${t}`, average_rating: 5, moods: [],
          lovers: [{ username: "maya", display_name: "Maya Lee", avatar_url: null, rating: 10 }],
        })),
      }),
  } as unknown as SupabaseClient;
}

const read = (titles: string[]) =>
  titles.map((t, i) => ({ id: `ub-${i}`, status: "finished", rating: null, moods: null, reviewed_at: null, updated_at: `2026-12-0${i + 1}`, own_series_name: null, own_series_position: null, book: find(t) }));

async function discover() {
  const { loadDiscover } = await import("./discovery");
  const rows = await loadDiscover(database(), "me");
  return Object.fromEntries(rows.map((r) => [r.id, r.items.map((s) => [s.candidate.title, s.reason, s.social])]));
}

beforeEach(() => {
  mine = [];
  dismissed = [];
  honored = [];
  loved = ["This Inevitable Ruin"];
  vi.stubGlobal("fetch", async () => new Response("{}", { status: 200 }));
});

describe("Discover and series", () => {
  it("shows a newcomer the first book of the series a friend loves", async () => {
    expect(await discover()).toEqual({ friends: [["Dungeon Crawler Carl", "Book 1 of a series Maya loves", null]] });
  });

  it("shows somebody five books in the sixth, once, and says who loves the series", async () => {
    mine = read(dcc.slice(0, 5));
    expect(await discover()).toEqual({
      series: [["The Eye of the Bedlam Bride", "Book 6 of Dungeon Crawler Carl", "Maya loves this series"]],
    });
  });

  it("offers the next book from friends while they're still in the middle of one", async () => {
    mine = read(dcc.slice(0, 5));
    mine[4].status = "reading";
    expect(await discover()).toEqual({ friends: [["The Eye of the Bedlam Bride", "Next for you in a series Maya loves", null]] });
  });

  it("starts with the book itself, not a box set, however the series is written", async () => {
    loved = ["Harry Potter and the Goblet of Fire", "Golden Son"];
    expect((await discover()).friends.map(([title]) => title)).toEqual(["Harry Potter and the Sorcerer's Stone", "Red Rising"]);
  });

  it("asks Open Library for a first book we don't have", async () => {
    loved = ["Golden Son"];
    const at = books.findIndex((b) => b.title === "Red Rising");
    const [ours] = books.splice(at, 1);
    vi.stubGlobal("fetch", async () => Response.json({ docs: [{ key: "/works/OL1W", title: "Red Rising", author_name: ["Pierce Brown"] }] }));
    const { friends } = await discover();
    books.push(ours);
    expect(friends).toEqual([["Red Rising", "Book 1 of a series Maya loves", null]]);
  });
});

describe("Discover and awards", () => {
  const entry = (title: string, author: string, won: boolean, workId: string | null = "OL1W") => ({ title, authors: [author], won, workId });

  it("shows every winner and nominee of the newest year, those the reader has or turned down too", async () => {
    loved = [];
    mine = read(["Red Rising"]);
    honored = [
      {
        year: 2025,
        entries: [
          entry("Red Rising", "Pierce Brown", true, "OL3W"),
          // Three by one author, and one Open Library doesn't have: other rows would drop some.
          ...["Mice 1961", "Mice 1962", "Mice 1963"].map((t, i) => entry(t, "Stacey Levine", false, `OL${i + 4}W`)),
          entry("No Match", "Nobody", false, null),
        ],
      },
      { year: 2024, entries: [entry("James", "Percival Everett", true, "OL1W")] },
    ];
    dismissed = [{ item_key: "ol:OL4W", title: "Mice 1961", authors: ["Stacey Levine"], until: null, reason: "author" }];
    const { loadDiscover } = await import("./discovery");
    const row = (await loadDiscover(database(), "me")).find((r) => r.id === "awards")!;
    expect(row.items.map((s) => [s.candidate.title, s.reason, s.shelf ?? null])).toEqual([
      ["Red Rising", "Won the Pulitzer, 2025", "finished"],
      ["Mice 1961", "Finalist for the Pulitzer, 2025", null],
      ["Mice 1962", "Finalist for the Pulitzer, 2025", null],
      ["Mice 1963", "Finalist for the Pulitzer, 2025", null],
      ["No Match", "Finalist for the Pulitzer, 2025", null],
    ]);
    expect(row.items.every((s) => s.whole)).toBe(true);
    // Half a list would be wrong too: by length there is no row.
    expect((await loadDiscover(database(), "me", { filters: { length: "short" } })).map((r) => r.id)).not.toContain("awards");
  });
});

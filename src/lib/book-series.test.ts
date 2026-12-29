import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("next/cache", () => ({ unstable_cache: (work: unknown) => work }));
const later: (() => Promise<unknown>)[] = [];
vi.mock("next/server", () => ({ after: (work: () => Promise<unknown>) => later.push(work) }));

let due: Record<string, unknown>[] = [];
let toCount: string[] = [];
const counts: unknown[] = [];
const saved: { id: string; values: Record<string, unknown> }[] = [];
vi.mock("@/lib/supabase/admin", () => ({
  createAdminClient: () => ({
    rpc: async (name: string, args: Record<string, unknown>) => {
      if (name === "series_catch_up_batch") return { data: due, error: null };
      if (name === "series_to_count") return { data: toCount.map((id) => ({ hardcover_series_id: id })), error: null };
      counts.push(args.p_counts);
      return { data: null, error: null };
    },
    from: () => ({
      update: (values: Record<string, unknown>) => ({
        eq: (_: string, id: string) => ({
          is: async () => {
            saved.push({ id, values });
            return { error: null };
          },
        }),
      }),
    }),
  }),
}));

const butcher = { id: "b5", title: "The Butcher’s Masquerade", authors: ["Matt Dinniman"], isbn13: "9782487700383", audible_asin: "B09ZJ82C7Y" };
const link = { position: 5, featured: true, series: { id: 7, name: "Dungeon Crawler Carl", slug: "dungeon-crawler-carl" } };

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status });

interface Catalogs {
  isbn?: unknown[];
  /** Books on Hardcover by exact title. */
  titles?: Record<string, unknown[]>;
  series?: unknown[];
  hardcoverStatus?: number;
  audible?: unknown;
  audibleStatus?: number;
}

function stubCatalogs(c: Catalogs) {
  const seen: string[] = [];
  vi.stubGlobal("fetch", async (input: string, init?: RequestInit) => {
    const url = new URL(String(input));
    seen.push(url.host);
    if (url.host === "api.audible.com") return json(c.audible ?? {}, c.audibleStatus ?? (c.audible ? 200 : 404));
    if (c.hardcoverStatus) return json({}, c.hardcoverStatus);
    const { variables } = JSON.parse(String(init?.body)) as { variables: { titles?: string[]; ids?: number[] } };
    if (variables.ids) return json({ data: { series: (c.series ?? []).filter((s) => variables.ids!.includes((s as { id: number }).id)) } });
    return variables.titles
      ? json({ data: { books: variables.titles.flatMap((t) => c.titles?.[t] ?? []) } })
      : json({ data: { editions: c.isbn ?? [] } });
  });
  return seen;
}

beforeEach(() => {
  vi.resetModules();
  vi.useFakeTimers({ toFake: ["setTimeout"], shouldAdvanceTime: true, advanceTimeDelta: 200 });
  vi.spyOn(console, "warn").mockImplementation(() => {});
  saved.length = 0;
  counts.length = 0;
  toCount = [];
  due = [butcher];
  vi.stubEnv("HARDCOVER_API_TOKEN", "t");
});
afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

const run = async () => (await import("./book-series")).catchUpSeries();

describe("looking up the series of books on people's shelves", () => {
  it("takes Hardcover's answer for the book's own ISBN, and asks nobody else", async () => {
    const seen = stubCatalogs({ isbn: [{ isbn_13: butcher.isbn13, book: { book_series: [link] } }] });
    expect(await run()).toEqual({ configured: true, checked: 1, found: 1, failed: 0, counted: 0 });
    expect(saved[0]).toMatchObject({
      id: "b5",
      values: { series_name: "Dungeon Crawler Carl", series_position: 5, series_slug: "dungeon-crawler-carl", hardcover_series_id: "7" },
    });
    expect(seen).toEqual(["api.hardcover.app"]);
  });

  it("finds a title written with the other apostrophe, by the same author only", async () => {
    const by = (name: string, series: unknown) => ({ contributions: [{ author: { name } }], book_series: [series] });
    stubCatalogs({
      titles: { "The Butcher's Masquerade": [by("Somebody Else", { ...link, series: { ...link.series, name: "Other" } }), by("Matt Dinniman", link)] },
    });
    await run();
    expect(saved[0].values).toMatchObject({ series_name: "Dungeon Crawler Carl", series_position: 5 });
  });

  it("falls back to Audible when Hardcover has nothing or is down", async () => {
    const audible = { product: { asin: butcher.audible_asin, title: "The Butcher's Masquerade", series: [{ title: "Dungeon Crawler Carl", sequence: "5" }] } };
    stubCatalogs({ audible });
    await run();
    stubCatalogs({ hardcoverStatus: 500, audible });
    await run();
    expect(saved.map((s) => s.values)).toEqual([
      expect.objectContaining({ series_name: "Dungeon Crawler Carl", series_position: 5, hardcover_series_id: null }),
      expect.objectContaining({ series_name: "Dungeon Crawler Carl", series_position: 5, hardcover_series_id: null }),
    ]);
  });

  it("remembers a book that is in no series, but not one a catalog couldn't answer for", async () => {
    stubCatalogs({});
    expect(await run()).toEqual({ configured: true, checked: 1, found: 0, failed: 0, counted: 0 });
    expect(Object.keys(saved[0].values)).toEqual(["series_checked_at"]);
    saved.length = 0;
    stubCatalogs({ hardcoverStatus: 500 });
    expect(await run()).toEqual({ configured: true, checked: 0, found: 0, failed: 1, counted: 0 });
    expect(saved).toEqual([]);
  });

  it("stops asking when the catalogs keep failing", async () => {
    due = Array.from({ length: 30 }, (_, i) => ({ ...butcher, id: `b${i}` }));
    stubCatalogs({ hardcoverStatus: 429, audibleStatus: 503 });
    expect(await run()).toMatchObject({ checked: 0, failed: 10 });
  });
});

describe("counting a series' books", () => {
  const carl = {
    id: 7,
    books_count: 14,
    primary_books_count: 9,
    book_series: [
      { position: 8, book: { release_date: "2026-05-12", release_year: 2026 } },
      { position: 9, book: { release_date: null, release_year: null } },
    ],
  };

  it("saves how many are out, and says which series Hardcover doesn't have", async () => {
    due = [];
    toCount = ["7", "8"];
    stubCatalogs({ series: [carl] });
    expect(await run()).toEqual({ configured: true, checked: 0, found: 0, failed: 0, counted: 1 });
    expect(counts).toEqual([[{ id: "7", known: true, books_out: 8 }, { id: "8", known: false, books_out: null }]]);
  });

  it("leaves the numbers alone when Hardcover doesn't answer", async () => {
    due = [];
    toCount = ["7"];
    stubCatalogs({ hardcoverStatus: 429 });
    expect(await run()).toMatchObject({ counted: 0 });
    expect(counts).toEqual([]);
  });
});

describe("the series of an author's titles", () => {
  const hickman = { title: "East of West", contributions: [{ author: { name: "Jonathan Hickman" } }], book_series: [{ ...link, position: 1 }] };
  /** Hardcover answering after `ms`, unless it's given up first. */
  const slow = (ms: number) =>
    vi.stubGlobal("fetch", (_: string, init: RequestInit) =>
      new Promise((done, fail) => {
        init.signal?.addEventListener("abort", () => fail(new Error("aborted")));
        setTimeout(() => done(json({ data: { books: [hickman] } })), ms);
      }),
    );
  const ask = async (waitMs: number) => (await import("./book-series")).seriesOfTitles("Jonathan Hickman", ["East of West"], waitMs);

  beforeEach(() => void (later.length = 0));

  it("is there when Hardcover answers in time", async () => {
    slow(400);
    expect(await ask(1000)).toEqual({ "East of West": { name: "Dungeon Crawler Carl", position: 1 } });
    expect(later).toHaveLength(0);
  });

  it("isn't waited for past that, but the answer is still collected for next time", async () => {
    slow(4000);
    expect(await ask(1000)).toEqual({});
    expect(later).toHaveLength(1);
    expect(await later[0]()).toEqual({ "East of West": { name: "Dungeon Crawler Carl", position: 1 } });
  });

  it("is empty when Hardcover is down", async () => {
    stubCatalogs({ hardcoverStatus: 500 });
    expect(await ask(1000)).toEqual({});
    expect(later).toHaveLength(0);
  });
});

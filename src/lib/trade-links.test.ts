import { afterEach, beforeEach, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const rpcCalls: { fn: string; args: Record<string, unknown> }[] = [];
let due: { id: string; isbn13: string }[] = [];
vi.mock("@/lib/supabase/admin", () => ({
  createAdminClient: () => ({
    rpc: async (fn: string, args: Record<string, unknown>) => {
      rpcCalls.push({ fn, args });
      if (fn === "trade_link_due" || fn === "trade_link_batch") return { data: due, error: null };
      return { data: true, error: null };
    },
  }),
}));

beforeEach(() => {
  rpcCalls.length = 0;
  vi.stubEnv("METRON_API_TOKEN", "t");
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

const json = (body: unknown) => new Response(JSON.stringify(body), { status: 200 });

/** A pretend Grand Comics Database (ISBN stored as printed) and Metron. */
function stubCatalogs(seen: string[]) {
  vi.stubGlobal("fetch", async (input: string) => {
    const url = new URL(String(input));
    seen.push(`${url.host}${url.pathname}?${url.searchParams}`);
    if (url.host === "www.comics.org" && url.pathname === "/api/v2/issues/") {
      return json({ results: url.searchParams.get("isbn") === "978-0-7851-3123-6" ? [{ id: 355012, variant_of: null }] : [] });
    }
    if (url.host === "www.comics.org" && url.pathname === "/api/v2/reprints/") {
      return json({
        results: [1, 2, 3, 4, 5].flatMap((n) => [
          { origin_issue: { id: 900 + n, series_name: "World War Hulk", descriptor: String(n) } },
          { origin_issue: { id: 900 + n, series_name: "World War Hulk", descriptor: String(n) } },
        ]),
      });
    }
    if (url.host === "metron.cloud" && url.pathname === "/api/issue/") return json({ results: [{ id: 41 }] });
    if (url.host === "metron.cloud" && url.pathname === "/api/issue/41/") {
      return json({ id: 41, number: "1", series: { id: 7, name: "World War Hulk", year_began: 2007 } });
    }
    if (url.host === "metron.cloud" && url.pathname === "/api/series/7/issue_list/") {
      return json({ next: null, results: [1, 2, 3, 4, 5].map((n) => ({ id: 40 + n, number: String(n) })) });
    }
    return new Response("{}", { status: 404 });
  });
}

it("finds a Books-tab trade by its printed ISBN and saves its issues with their Metron ids", async () => {
  const seen: string[] = [];
  stubCatalogs(seen);
  due = [{ id: "book-1", isbn13: "9780785131236" }];
  const { linkTradeIfDue } = await import("./trade-links");
  await linkTradeIfDue("book-1");

  const save = rpcCalls.find((c) => c.fn === "set_trade_collects");
  expect(save?.args).toEqual({
    p_book: "book-1",
    p_gcd_id: "355012",
    p_metron_ids: ["41", "42", "43", "44", "45"],
    p_label: "World War Hulk #1–5",
  });
  // One GCD lookup hit, one reprint list, and Metron: one id lookup, one issue, one series list.
  expect(seen.filter((s) => s.startsWith("www.comics.org"))).toHaveLength(2);
  expect(seen.filter((s) => s.startsWith("metron.cloud"))).toHaveLength(3);
});

it("marks a book asked when the database doesn't have it", async () => {
  const seen: string[] = [];
  stubCatalogs(seen);
  due = [{ id: "book-2", isbn13: "9780316769488" }];
  const { linkTradeIfDue } = await import("./trade-links");
  await linkTradeIfDue("book-2");
  expect(rpcCalls.find((c) => c.fn === "set_trade_collects")?.args).toEqual({
    p_book: "book-2",
    p_gcd_id: null,
    p_metron_ids: null,
    p_label: null,
  });
  expect(seen.every((s) => s.startsWith("www.comics.org/api/v2/issues/"))).toBe(true);
});

it("leaves the book for later when the database can't be reached", async () => {
  vi.stubGlobal("fetch", async () => {
    throw new Error("offline");
  });
  due = [{ id: "book-3", isbn13: "9780785131236" }];
  const { catchUpTradeLinks } = await import("./trade-links");
  const report = await catchUpTradeLinks();
  expect(report).toMatchObject({ configured: true, checked: 0, failed: 1 });
  expect(rpcCalls.some((c) => c.fn === "set_trade_collects")).toBe(false);
});

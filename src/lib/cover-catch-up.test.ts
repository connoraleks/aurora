import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

/** Suggested books waiting for a cover: none here (suggested-covers.test.ts covers those). */
const nothingWaiting = (): unknown => {
  const q: Record<string, unknown> = { then: (done: (r: unknown) => unknown) => Promise.resolve({ data: [], error: null }).then(done) };
  for (const step of ["select", "or", "order", "limit", "eq", "in", "not"]) q[step] = () => q;
  return q;
};
const rpcCalls: { fn: string; args: Record<string, unknown> }[] = [];
let due: Record<string, unknown>[] = [];
vi.mock("@/lib/supabase/admin", () => ({
  createAdminClient: () => ({
    from: nothingWaiting,
    rpc: async (fn: string, args: Record<string, unknown>) => {
      rpcCalls.push({ fn, args });
      if (fn === "cover_catch_up_batch") return { data: due, error: null };
      return { data: true, error: null };
    },
  }),
}));

const HARDCOVER = "https://assets.hardcover.app/edition/1/a.jpg";
const GOOGLE = "http://books.google.com/books/content?id=abcd1234&printsec=frontcover&img=1&zoom=1&edge=curl&source=gbs_api";
const GOOGLE_SAVED = "https://books.google.com/books/content?id=abcd1234&printsec=frontcover&img=1&zoom=1&source=gbs_api";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status });
const mirror = { id: "b1", title: "Behind the Mirror", authors: ["Taran Armstrong"], isbn13: "9781464224539", open_library_id: "OL42434411W", cover_url: null };

interface Catalogs {
  openLibraryCover?: number;
  openLibraryStatus?: number;
  hardcover?: unknown[];
  hardcoverStatus?: number;
  google?: unknown[];
}

function stubCatalogs(c: Catalogs, seen: string[] = []) {
  vi.stubGlobal("fetch", async (input: string) => {
    const url = new URL(String(input));
    seen.push(url.host);
    if (url.host === "openlibrary.org") {
      if (c.openLibraryStatus) return json({}, c.openLibraryStatus);
      if (url.pathname.endsWith("/editions.json")) {
        return json({
          size: 1,
          entries: [{ key: "/books/OL1M", title: "Behind the Mirror", languages: [{ key: "/languages/eng" }], ...(c.openLibraryCover ? { covers: [c.openLibraryCover] } : {}) }],
        });
      }
      return json({ title: "Behind the Mirror" });
    }
    if (url.host === "covers.openlibrary.org") return json({ width: 330, height: 500 });
    if (url.host === "api.hardcover.app") return c.hardcoverStatus ? json({}, c.hardcoverStatus) : json({ data: { editions: c.hardcover ?? [] } });
    if (url.host === "www.googleapis.com") return json({ items: c.google ?? [] });
    return json({}, 404);
  });
  return seen;
}

const saved = () => rpcCalls.filter((c) => c.fn === "refresh_book_cover").map((c) => c.args);

beforeEach(() => {
  vi.resetModules();
  vi.useFakeTimers({ toFake: ["setTimeout"], shouldAdvanceTime: true, advanceTimeDelta: 200 });
  vi.spyOn(console, "warn").mockImplementation(() => {});
  rpcCalls.length = 0;
  due = [mirror];
  vi.stubEnv("HARDCOVER_API_TOKEN", "t");
});
afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

describe("looking again for missing covers", () => {
  it("takes Open Library's cover when it has one, and asks nobody else", async () => {
    const seen = stubCatalogs({ openLibraryCover: 77, hardcover: [{ image: { url: HARDCOVER, width: 400, height: 600 } }] });
    const { catchUpCovers } = await import("./covers");
    expect(await catchUpCovers()).toEqual({ configured: true, checked: 1, found: 1, failed: 0, suggested: 0 });
    expect(saved()[0]).toMatchObject({ p_book: "b1", p_cover_url: "https://covers.openlibrary.org/b/id/77-L.jpg" });
    expect(seen).not.toContain("www.googleapis.com");
  });

  it("falls back to Hardcover's picture of the book's own edition", async () => {
    stubCatalogs({ hardcover: [{ image: { url: HARDCOVER, width: 400, height: 600 }, book: { image: { url: HARDCOVER.replace("a.jpg", "book.jpg"), width: 900, height: 1400 } } }] });
    const { catchUpCovers } = await import("./covers");
    await catchUpCovers();
    expect(saved()[0]).toMatchObject({ p_cover_url: HARDCOVER });
  });

  it("uses the book's picture on Hardcover when that edition only has an audiobook tile", async () => {
    stubCatalogs({ hardcover: [{ image: { url: HARDCOVER.replace("a.jpg", "tile.jpg"), width: 2400, height: 2400 }, book: { image: { url: HARDCOVER, width: 400, height: 600 } } }] });
    const { catchUpCovers } = await import("./covers");
    await catchUpCovers();
    expect(saved()[0]).toMatchObject({ p_cover_url: HARDCOVER });
  });

  it("then asks Google Books, for the same book only", async () => {
    stubCatalogs({
      hardcoverStatus: 500,
      google: [
        { id: "other000", volumeInfo: { title: "Behind the Mirror", authors: ["Somebody Else"], imageLinks: { thumbnail: GOOGLE.replace("abcd1234", "other000") } } },
        {
          id: "abcd1234",
          volumeInfo: { title: "Behind the Mirror", authors: ["Taran Armstrong"], industryIdentifiers: [{ type: "ISBN_13", identifier: "9781464224539" }], imageLinks: { thumbnail: GOOGLE } },
        },
      ],
    });
    const { catchUpCovers } = await import("./covers");
    await catchUpCovers();
    expect(saved()[0]).toMatchObject({ p_cover_url: GOOGLE_SAVED });
  });

  it("still asks the others when Open Library doesn't know the book", async () => {
    stubCatalogs({ openLibraryStatus: 404, hardcover: [{ image: { url: HARDCOVER, width: 400, height: 600 } }] });
    const { catchUpCovers } = await import("./covers");
    await catchUpCovers();
    expect(saved()[0]).toMatchObject({ p_cover_url: HARDCOVER, p_open_library_id: null });
  });

  it("records a check that found nothing, and never renames the book", async () => {
    stubCatalogs({});
    const { catchUpCovers } = await import("./covers");
    expect(await catchUpCovers()).toEqual({ configured: true, checked: 1, found: 0, failed: 0, suggested: 0 });
    expect(saved()).toEqual([{ p_book: "b1", p_cover_url: null, p_open_library_id: "OL42434411W", p_title: null }]);
  });

  it("leaves a book for the next run when Open Library is down", async () => {
    stubCatalogs({ openLibraryStatus: 500 });
    const { catchUpCovers } = await import("./covers");
    expect(await catchUpCovers()).toEqual({ configured: true, checked: 0, found: 0, failed: 1, suggested: 0 });
    expect(saved()).toEqual([]);
  });
});

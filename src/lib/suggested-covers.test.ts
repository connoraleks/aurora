import { beforeEach, describe, expect, it, vi } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { BookCandidate } from "@/domain/book-search";

/**
 * A suggestion's cover from the row to the shelf: what it shows, what is looked up for next
 * time, and that adding the book keeps the cover it was suggested with. The catalog and the
 * kept picks are stand-in tables.
 */
vi.mock("server-only", () => ({}));

const background: (() => Promise<unknown>)[] = [];
vi.mock("next/server", () => ({ after: (work: () => Promise<unknown>) => background.push(work) }));

type Row = Record<string, unknown>;
const tables: Record<string, Row[]> = { books: [], work_covers: [], user_books: [] };
const saved: Row[] = [];

function database() {
  const from = (table: string) => {
    let rows = tables[table];
    let change: Row | null = null;
    const keep = (test: (r: Row) => boolean) => ((rows = rows.filter(test)), q);
    const q: Record<string, unknown> = {
      select: () => q, order: () => q, limit: () => q,
      eq: (c: string, v: unknown) => (c in (rows[0] ?? {}) ? keep((r) => r[c] === v) : q),
      is: () => q,
      in: (c: string, v: unknown[]) => keep((r) => v.includes(r[c])),
      not: (c: string) => keep((r) => r[c] != null),
      or: () => keep((r) => r.checked_at == null),
      update: (values: Row) => ((change = values), q),
      upsert: (values: Row[]) => {
        for (const v of values)
          if (!tables[table].some((r) => r.open_library_id === v.open_library_id && r.lang === v.lang))
            tables[table].push({ cover_url: null, work_title: null, local_title: null, checked_at: null, ...v });
        return q;
      },
      then: (done: (r: unknown) => unknown) => {
        if (change) for (const r of rows) Object.assign(r, change);
        return Promise.resolve({ data: rows, error: null }).then(done);
      },
    };
    return q;
  };
  return {
    from,
    rpc: async (fn: string, args: Row) => {
      if (fn === "refresh_book_cover") saved.push(args);
      return { data: fn === "cover_catch_up_batch" ? [] : true, error: null };
    },
  } as unknown as SupabaseClient;
}
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => database() }));

const cover = (id: number) => `https://covers.openlibrary.org/b/id/${id}-L.jpg`;
// Operation Bounce House: the work's first cover is the German one, Ace's is the one to show.
const OBH = "OL44660264W";
const GERMAN = 15260319;
const ACE = 15154427;
const suggestion = (openLibraryId: string | null = OBH, coverId = GERMAN): BookCandidate => ({
  title: "Operation Bounce House", subtitle: null, authors: ["Matt Dinniman"], coverUrl: cover(coverId),
  publishedYear: 2026, pageCount: 400, isbn13: null, openLibraryId, googleBooksId: null,
});
const asked: string[] = [];
/** Ace's records on Open Library, and where each cover came from; a test can add to them. */
let aceEditions: Row[] = [];
let sources: Record<string, string> = {};

async function wear(books: BookCandidate[], lang = "eng") {
  const { wearLibraryCovers } = await import("./suggested-covers");
  await wearLibraryCovers(database(), books, lang);
  return books.map((b) => b.coverUrl);
}
const runBackground = async () => {
  for (const work of background.splice(0)) await work();
};

beforeEach(() => {
  vi.resetModules();
  vi.useFakeTimers({ toFake: ["setTimeout"], shouldAdvanceTime: true, advanceTimeDelta: 200 });
  for (const t of Object.keys(tables)) tables[t] = [];
  saved.length = asked.length = background.length = 0;
  aceEditions = [{ key: "/books/OL2M", covers: [ACE] }];
  sources = {};
  vi.stubGlobal("fetch", async (input: string) => {
    const url = new URL(String(input));
    asked.push(url.pathname);
    if (url.pathname.endsWith("/editions.json"))
      return Response.json({
        size: 2,
        entries: [
          { key: "/books/OL1M", title: "Operation Bounce House", languages: [{ key: "/languages/ger" }], covers: [GERMAN], publishers: ["TOR"] },
          ...aceEditions.map((e) => ({ title: "Operation Bounce House", languages: [{ key: "/languages/eng" }], publishers: ["Ace"], isbn_13: ["9780593956090"], ...e })),
        ],
      });
    if (url.host === "covers.openlibrary.org") return Response.json({ width: 330, height: 500, source_url: sources[/(\d+)\.json$/.exec(url.pathname)?.[1] ?? ""] });
    return Response.json({ title: "Operation Bounce House" });
  });
});

describe("suggested covers", () => {
  it("shows the catalog's cover once it was checked", async () => {
    tables.books = [{ id: "b", open_library_id: OBH, cover_url: cover(1), cover_checked_at: "2026-12-01", merged_into: null }];
    tables.work_covers = [{ open_library_id: OBH, lang: "eng", cover_url: cover(2), checked_at: "2026-12-01" }];
    expect(await wear([suggestion()])).toEqual([cover(1)]);
    expect(background).toHaveLength(0);
  });

  it("follows an entry that was joined to another", async () => {
    tables.books = [
      { id: "a", open_library_id: OBH, cover_url: cover(1), cover_checked_at: "2026-12-01", merged_into: "b" },
      { id: "b", open_library_id: null, cover_url: cover(3), cover_checked_at: "2026-12-01", merged_into: null },
    ];
    expect(await wear([suggestion()])).toEqual([cover(3)]);
  });

  it("doesn't trust a catalog cover nobody checked", async () => {
    tables.books = [{ id: "b", open_library_id: OBH, cover_url: cover(GERMAN), cover_checked_at: null, merged_into: null }];
    tables.work_covers = [{ open_library_id: OBH, lang: "eng", cover_url: cover(ACE), checked_at: "2026-12-01" }];
    expect(await wear([suggestion()])).toEqual([cover(ACE)]);
  });

  it("looks a new one up after the page, and shows it to everybody from then on", async () => {
    expect(await wear([suggestion(), suggestion(null, 9)])).toEqual([cover(GERMAN), cover(9)]);
    await runBackground();
    expect(await wear([suggestion()])).toEqual([cover(ACE)]);
    // Answered: nothing left to look up.
    expect(background).toHaveLength(0);
    // Another language has its own answer.
    expect(await wear([suggestion()], "ger")).toEqual([cover(GERMAN)]);
    expect(background).toHaveLength(1);
  });

  it("takes a clean picture over a library's scan of the same edition", async () => {
    const scan = "https://archive.org/download/isbn_9780593956090/page/cover_w500_h500.jpg";
    sources = { [ACE]: scan, 21: scan };
    aceEditions = [{ key: "/books/OL2M", covers: [ACE] }, { key: "/books/OL3M", covers: [21, 22] }, { key: "/books/OL4M", covers: [23], isbn_13: ["9781399745123"] }];
    await wear([suggestion()]);
    await runBackground();
    expect(await wear([suggestion()])).toEqual([cover(22)]);
  });

  it("keeps the library's scan when that edition has no other picture", async () => {
    sources = { [ACE]: "https://archive.org/download/isbn_9780593956090/page/cover_w500_h500.jpg" };
    // A clean cover of another edition is another cover: not ours to swap in.
    aceEditions = [{ key: "/books/OL2M", covers: [ACE] }, { key: "/books/OL4M", covers: [23], isbn_13: ["9781399745123"] }];
    await wear([suggestion()]);
    await runBackground();
    expect(await wear([suggestion()])).toEqual([cover(ACE)]);
  });

  it("keeps the cover when the book is added, without asking again", async () => {
    await wear([suggestion()]);
    await runBackground();
    asked.length = 0;
    tables.user_books = [{ book: { id: "new", title: "Operation Bounce House", authors: ["Matt Dinniman"], isbn13: null, open_library_id: OBH, cover_url: cover(ACE) } }];
    const { refreshShelfCovers } = await import("./covers");
    await refreshShelfCovers(database(), "me", "eng");
    expect(saved).toMatchObject([{ p_book: "new", p_cover_url: cover(ACE), p_open_library_id: OBH, p_title: null }]);
    expect(asked).toEqual([]);
  });

  it("leaves a work waiting when Open Library is down", async () => {
    vi.spyOn(console, "warn").mockImplementation(() => {});
    await wear([suggestion()]);
    vi.stubGlobal("fetch", async () => new Response("{}", { status: 500 }));
    await runBackground();
    expect(tables.work_covers).toMatchObject([{ open_library_id: OBH, checked_at: null }]);
    expect(await wear([suggestion()])).toEqual([cover(GERMAN)]);
  });
});

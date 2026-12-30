import { beforeEach, describe, expect, it, vi } from "vitest";
import sharp from "sharp";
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
/** Sizes of the covers that aren't 330x500, and the plain color each picture is painted in. */
let sizes: Record<string, [number, number]> = {};
let paint: Record<string, string> = {};

async function wear(books: BookCandidate[], lang = "eng", options?: { lookUp?: boolean }) {
  const { wearLibraryCovers } = await import("./suggested-covers");
  await wearLibraryCovers(database(), books, lang, options);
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
  sizes = {};
  paint = {};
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
    if (url.host === "covers.openlibrary.org") {
      const id = /\/(\d+)/.exec(url.pathname)?.[1] ?? "";
      if (url.pathname.endsWith(".jpg")) {
        if (!paint[id]) return new Response(null, { status: 404 });
        const picture = await sharp({ create: { width: 180, height: 270, channels: 3, background: paint[id] } }).jpeg().toBuffer();
        return new Response(new Uint8Array(picture));
      }
      const [width, height] = sizes[id] ?? [330, 500];
      return Response.json({ width, height, source_url: sources[id] });
    }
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

  it("leaves new ones alone when asked not to look any up", async () => {
    tables.work_covers = [{ open_library_id: "OL1W", lang: "eng", cover_url: cover(5), checked_at: "2026-12-01" }];
    expect(await wear([suggestion("OL1W"), suggestion()], "eng", { lookUp: false })).toEqual([cover(5), cover(GERMAN)]);
    expect(background).toHaveLength(0);
    expect(tables.work_covers).toHaveLength(1);
  });

  it("takes a bigger copy of a tiny cover's art from another edition", async () => {
    // Golden Son: the ebook had 266x400, the hardcover the same art at 1684x2560.
    sizes = { [ACE]: [266, 400], 31: [1000, 1500], 32: [1684, 2560], 33: [280, 420] };
    paint = { [ACE]: "#101010", 31: "#c03030", 32: "#141210", 33: "#101010" };
    const edition = (id: number) => ({ key: `/books/OL${id}M`, covers: [id], isbn_13: [`97800000000${id}`] });
    aceEditions = [{ key: "/books/OL2M", covers: [ACE] }, edition(31), edition(33), edition(32)];
    await wear([suggestion()]);
    await runBackground();
    // Not 31, a different design, nor 33, which is tiny too.
    expect(await wear([suggestion()])).toEqual([cover(32)]);
  });

  it("takes a bigger copy from the same edition, but only of the same art", async () => {
    // Kafka on the Shore: somebody had added a phone's screenshot of a food list to its edition.
    sizes = { [ACE]: [300, 445], 41: [720, 1608], 42: [1000, 1500], 43: [1000, 1500] };
    paint = { [ACE]: "#101010", 41: "#101010", 42: "#c03030", 43: "#121110" };
    aceEditions = [{ key: "/books/OL2M", covers: [ACE, 41, 42] }];
    await wear([suggestion()]);
    await runBackground();
    expect(await wear([suggestion()])).toEqual([cover(ACE)]);

    vi.resetModules();
    tables.work_covers = [];
    aceEditions = [{ key: "/books/OL2M", covers: [ACE, 41, 42, 43] }];
    await wear([suggestion()]);
    await runBackground();
    expect(await wear([suggestion()])).toEqual([cover(43)]);
  });

  it("keeps a tiny cover when no other edition has its art, or the pictures can't be read", async () => {
    sizes = { [ACE]: [266, 400], 31: [1000, 1500] };
    paint = { [ACE]: "#101010", 31: "#c03030" };
    aceEditions = [{ key: "/books/OL2M", covers: [ACE] }, { key: "/books/OL31M", covers: [31], isbn_13: ["9780000000031"] }];
    await wear([suggestion()]);
    await runBackground();
    expect(await wear([suggestion()])).toEqual([cover(ACE)]);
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

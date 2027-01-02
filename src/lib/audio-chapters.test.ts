import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

let saved: { chapters: unknown[]; seconds: number | null } | null = null;
let length: { audio_seconds: number; onlyWhenEmpty: boolean } | null = null;
let pages: number | null = null;
vi.mock("@/lib/supabase/admin", () => ({
  createAdminClient: () => ({
    rpc: async (_: string, args: { p_chapters: unknown[]; p_audio_seconds: number | null }) => {
      saved = { chapters: args.p_chapters, seconds: args.p_audio_seconds };
      return { data: args.p_chapters.length, error: null };
    },
    from: () => ({
      select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: { page_count: pages } }) }) }),
      update: (row: { audio_seconds: number }) => ({
        eq: () => ({
          is: (column: string, value: null) => ({
            select: async () => {
              length = { ...row, onlyWhenEmpty: column === "audio_seconds" && value === null };
              return { data: [{ id: "book" }], error: null };
            },
          }),
        }),
      }),
    }),
  }),
}));

/** A pretend Audible with one recording, and Audnexus with its chapters. */
function stubAudible(title: string, minutes: number, chapters: number) {
  vi.stubGlobal("fetch", async (input: string) => {
    const { host } = new URL(String(input));
    if (host === "api.audible.com") {
      const product = { asin: "B00Q5NQ3DO", title, authors: [{ name: "Andy Weir" }], runtime_length_min: minutes, language: "english", format_type: "unabridged" };
      return Response.json({ products: [product] });
    }
    return Response.json({
      asin: "B00Q5NQ3DO",
      runtimeLengthSec: minutes * 60 + 9,
      chapters: Array.from({ length: chapters }, (_, i) => ({ title: `Chapter ${i + 1}`, startOffsetSec: i * 60 })),
    });
  });
}

const { audioLookupDue, lookUpAudio } = await import("./audio-chapters");
const book = (title: string) => ({ id: "book", title, authors: ["Andy Weir"], audible_asin: null });

beforeEach(() => {
  saved = length = pages = null;
});
afterEach(() => vi.unstubAllGlobals());

describe("lookUpAudio", () => {
  it("saves a short story's length, without chapters", async () => {
    stubAudible("The Egg", 8, 1);
    expect(await lookUpAudio(book("The Egg"))).toBe(true);
    expect(saved).toEqual({ chapters: [], seconds: null });
    expect(length).toEqual({ audio_seconds: 480, onlyWhenEmpty: true });
  });

  it("saves the length of a full reading that is one long track", async () => {
    stubAudible("The Martian", 653, 1);
    expect(await lookUpAudio(book("The Martian"))).toBe(true);
    expect(length?.audio_seconds).toBe(653 * 60 + 9);
  });

  it("saves chapters and length together when there are chapters", async () => {
    stubAudible("The Martian", 653, 26);
    expect(await lookUpAudio(book("The Martian"))).toBe(true);
    expect(saved?.seconds).toBe(653 * 60 + 9);
    expect(length).toBeNull();
  });

  it("only marks a long book as looked up when all there is is a few minutes", async () => {
    pages = 369;
    stubAudible("The Martian", 12, 1);
    expect(await lookUpAudio(book("The Martian"))).toBe(false);
    expect(saved?.chapters).toEqual([]);
    expect(length).toBeNull();
  });

  it("asks again with less when Audible knows the author by another name", async () => {
    stubAudible("The Martian", 653, 26);
    const audible = globalThis.fetch;
    const asked: string[] = [];
    vi.stubGlobal("fetch", async (input: string) => {
      const keywords = new URL(String(input)).searchParams.get("keywords");
      if (keywords) asked.push(keywords);
      return keywords?.includes("Andrew") ? Response.json({ products: [] }) : audible(input);
    });
    expect(await lookUpAudio({ ...book("The Martian: A Novel"), authors: ["Andrew T. Weir"] })).toBe(true);
    expect(asked).toEqual(["The Martian: A Novel Andrew T. Weir", "The Martian Weir"]);
    expect(saved?.chapters).toHaveLength(26);
  });

  it("answers false when Audible can't be reached, and marks nothing", async () => {
    vi.stubGlobal("fetch", async () => new Response("", { status: 503 }));
    vi.spyOn(console, "warn").mockImplementation(() => {});
    expect(await lookUpAudio(book("The Egg"))).toBe(false);
    expect(saved).toBeNull();
  });
});

describe("audioLookupDue", () => {
  const now = Date.parse("2027-01-20T00:00:00Z");
  const row = { audio_seconds: null, audio_chapters_checked_at: null, audio_chapters_source: null, comic_kind: null };

  it("asks about a new book, and again a month after finding nothing", () => {
    expect(audioLookupDue(row, now)).toBe(true);
    expect(audioLookupDue({ ...row, audio_chapters_checked_at: "2027-01-10T00:00:00Z" }, now)).toBe(false);
    expect(audioLookupDue({ ...row, audio_chapters_checked_at: "2027-01-10T00:00:00Z" }, now + 25 * 86_400_000)).toBe(true);
  });

  it("asks once more about a book without a length from before short recordings counted", () => {
    const before = { ...row, audio_chapters_checked_at: "2026-12-29T22:43:46Z" };
    expect(audioLookupDue(before, now)).toBe(true);
    expect(audioLookupDue({ ...before, audio_seconds: 480 }, now)).toBe(false);
  });

  it("asks once more about a book without a length from before other ways to write a title counted", () => {
    const wasteLands = { ...row, audio_chapters_checked_at: "2026-12-30T06:13:02Z" };
    expect(audioLookupDue(wasteLands, Date.parse("2027-01-03T00:00:00Z"))).toBe(true);
  });

  it("leaves comics and saved chapter lists alone", () => {
    expect(audioLookupDue({ ...row, comic_kind: "issue" }, now)).toBe(false);
    expect(audioLookupDue({ ...row, audio_chapters_source: "manual" }, now)).toBe(false);
  });
});

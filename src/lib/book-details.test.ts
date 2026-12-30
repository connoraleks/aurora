import type { SupabaseClient } from "@supabase/supabase-js";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("next/server", () => ({ after: () => {} }));
vi.mock("@/lib/audio-chapters", () => ({ audioLookupDue: () => false, lookUpAudio: async () => false }));

let saved: { write: string; args: Record<string, unknown> }[] = [];
vi.mock("@/lib/catalog-writes", () => ({
  saveToCatalog: async (write: string, args: Record<string, unknown>) => {
    saved.push({ write, args });
    return true;
  },
}));

const FRENCH = "Catabase, nom féminin, du grec ancien katábasis : descente du héros aux Enfers. Alice Law a tout donné pour réussir.";
const PORTUGUESE = "Alice Law tem apenas um objetivo: se tornar uma das mentes mais brilhantes da área de magia analítica.";
const ENGLISH = "Two graduate students must set aside their rivalry and journey to Hell to save the soul of their professor.";
const WORK = "/works/OL42397860W.json";
const EDITIONS = "/works/OL42397860W/editions.json";

const row = {
  id: "katabasis",
  title: "Katabasis",
  authors: ["R. F. Kuang"],
  isbn13: "9780063021501",
  open_library_id: "OL42397860W",
  google_books_id: null,
  description: null as string | null,
  description_source: null as string | null,
  details_checked_at: null as string | null,
  published_year: 2025,
  page_count: 560,
  audio_seconds: null,
  subjects: ["fantasy"],
  subjects_checked_at: "2026-12-30",
};
const client = (book: typeof row) =>
  ({ from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: book, error: null }) }) }) }) }) as unknown as SupabaseClient;

let asked: string[] = [];
/** Answers by path (Google's by its search too); anything else is a catalog that's down. */
function stubCatalogs(answers: Record<string, unknown>) {
  vi.stubGlobal("fetch", async (input: string) => {
    const url = new URL(String(input));
    const google = url.host === "www.googleapis.com";
    const key = google ? `google ${url.searchParams.get("q")!.split(":")[0]}` : url.pathname;
    asked.push(key);
    return key in answers ? Response.json(answers[key]) : new Response("", { status: 503 });
  });
}
const volume = (title: string, description: string) => ({ items: [{ volumeInfo: { title, description } }] });

const { loadBookDetails } = await import("./book-details");
const load = (book: Partial<typeof row> = {}) => loadBookDetails(client({ ...row, ...book }), row.id);

beforeEach(() => {
  saved = [];
  asked = [];
  vi.spyOn(console, "warn").mockImplementation(() => {});
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("loadBookDetails: the description's language", () => {
  it("passes over a French one for an edition's in English", async () => {
    stubCatalogs({ [WORK]: { description: FRENCH }, [EDITIONS]: { entries: [{ description: PORTUGUESE }, { description: ENGLISH }] } });
    expect(await load()).toMatchObject({ description: ENGLISH, descriptionSource: "open_library" });
    expect(saved).toEqual([{ write: "set_book_details", args: { p_book: "katabasis", p_description: ENGLISH, p_source: "open_library" } }]);
  });

  it("asks nobody else when the work's own is in English", async () => {
    stubCatalogs({ [WORK]: { description: ENGLISH } });
    expect((await load())?.description).toBe(ENGLISH);
    expect(asked).toEqual([WORK]);
  });

  it("asks Google by name when the ISBN is a translation's, for the same title only", async () => {
    const catalogs = { [WORK]: {}, [EDITIONS]: { entries: [] }, "google isbn": volume("Katabasis", PORTUGUESE) };
    stubCatalogs({ ...catalogs, "google intitle": volume("Summary of Katabasis", ENGLISH) });
    expect((await load())?.description).toBeNull();
    stubCatalogs({ ...catalogs, "google intitle": volume("Katabasis: A Novel", ENGLISH) });
    expect(await load()).toMatchObject({ description: ENGLISH, descriptionSource: "google_books" });
  });

  it("replaces one that was saved in French", async () => {
    stubCatalogs({ [WORK]: { description: FRENCH }, [EDITIONS]: { entries: [{ description: ENGLISH }] } });
    const book = { description: FRENCH, description_source: "open_library", details_checked_at: "2026-12-30" };
    expect((await load(book))?.description).toBe(ENGLISH);
    expect(saved).toEqual([
      { write: "replace_book_description", args: { p_book: "katabasis", p_was: FRENCH, p_description: ENGLISH, p_source: "open_library" } },
    ]);
  });

  it("takes a French one away when nobody has it in English, but not while Open Library is down", async () => {
    const book = { description: FRENCH, description_source: "open_library", details_checked_at: "2026-12-30" };
    stubCatalogs({ [WORK]: { description: FRENCH }, "google isbn": {}, "google intitle": {} });
    expect(await load(book)).toMatchObject({ description: null, descriptionSource: null, descriptionUrl: null });
    expect(saved).toEqual([]);
    stubCatalogs({ [WORK]: { description: FRENCH }, [EDITIONS]: { entries: [] }, "google isbn": {}, "google intitle": {} });
    expect((await load(book))?.description).toBeNull();
    expect(saved).toMatchObject([{ write: "replace_book_description", args: { p_description: null, p_source: null } }]);
  });

  it("leaves a saved English one, and one that isn't from a catalog, as they are", async () => {
    stubCatalogs({});
    expect((await load({ description: ENGLISH, description_source: "google_books", details_checked_at: "2026-12-30" }))?.description).toBe(ENGLISH);
    expect((await load({ description: FRENCH, details_checked_at: "2026-12-30" }))?.description).toBe(FRENCH);
    expect(asked).toEqual([]);
  });
});

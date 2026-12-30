import { beforeEach, describe, expect, it, vi } from "vitest";
import type { BookCandidate } from "@/domain/book-search";

/**
 * Every search result wears the cover the book has in a library, wherever the answer came from:
 * saved earlier, our own title index, or the catalogs. Heretics of Dune showed Open Library's
 * cover in Search and another one on the series' own page.
 */
vi.mock("server-only", () => ({}));
const background: (() => Promise<unknown>)[] = [];
vi.mock("next/server", () => ({ after: (work: () => Promise<unknown>) => background.push(work) }));
vi.mock("@/lib/hardcover-search", () => ({ hardcoverBookSearch: async () => [] }));

let savedAnswer: BookCandidate[] | null = null;
let index: Record<string, unknown>[] = [];
vi.mock("@/lib/supabase/admin", () => ({
  createAdminClient: () => {
    const q: Record<string, unknown> = {
      select: () => q, eq: () => q,
      abortSignal: () => q,
      maybeSingle: async () => ({ data: savedAnswer && { results: savedAnswer, fetched_at: new Date().toISOString() } }),
    };
    return { from: () => q, rpc: () => ({ abortSignal: async () => ({ data: index, error: null }) }) };
  },
}));

const LIBRARY = "https://covers.openlibrary.org/b/id/2-L.jpg";
const RAW = "https://covers.openlibrary.org/b/id/1-L.jpg";
const heretics = (): BookCandidate => ({
  title: "Heretics of Dune", subtitle: null, authors: ["Frank Herbert"], coverUrl: RAW, publishedYear: 1984,
  pageCount: 480, isbn13: null, openLibraryId: "OL893502W", googleBooksId: null,
});
const covers = async (books: BookCandidate[]) => {
  for (const b of books) if (b.openLibraryId === "OL893502W") b.coverUrl = LIBRARY;
};
const known = async () => new Map([["ol:OL893502W", { shelf: "read", readers: 0 }]]);

beforeEach(() => {
  vi.resetModules();
  background.length = 0;
  savedAnswer = null;
  index = [];
  vi.stubGlobal("fetch", async () =>
    Response.json({ docs: [{ key: "/works/OL893502W", title: "Heretics of Dune", author_name: ["Frank Herbert"], cover_i: 1, edition_count: 40, readinglog_count: 900 }] }),
  );
});

describe("search results' covers", () => {
  it("are the library's in a saved answer, and what you have is still tagged", async () => {
    savedAnswer = [heretics()];
    const { searchBooks, suggestBooks } = await import("./book-search");
    const asked = await suggestBooks("heretics", 12, "eng", { known, covers });
    expect(asked).toMatchObject({ partial: false, results: [{ coverUrl: LIBRARY, shelf: "read" }] });
    expect(await searchBooks("heretics", 12, "eng", { known, covers, saved: true })).toMatchObject([{ coverUrl: LIBRARY, shelf: "read" }]);
  });

  it("are the library's in the title index's suggestions", async () => {
    index = [{ key: "k", lang: "eng", title: "Heretics of Dune", subtitle: null, authors: ["Frank Herbert"], cover_url: RAW, published_year: 1984, page_count: 480, isbn13: null, open_library_id: "OL893502W", google_books_id: null, readers: 900, search_key: "heretics of dune frank herbert" }];
    const { suggestBooks } = await import("./book-search");
    expect(await suggestBooks("heret", 12, "eng", { known, covers })).toMatchObject({ partial: true, results: [{ coverUrl: LIBRARY }] });
  });

  it("are the library's in a new search", async () => {
    const { searchBooks } = await import("./book-search");
    const [first] = await searchBooks("heretics of dune", 12, "eng", { known, covers, saved: true });
    expect(first).toMatchObject({ title: "Heretics of Dune", coverUrl: LIBRARY, shelf: "read" });
  });
});

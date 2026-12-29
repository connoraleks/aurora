import { beforeEach, describe, expect, it, vi } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { AuthorBook } from "@/domain/author-catalog";
import type { SeriesResult } from "@/domain/series-search";

/** Series put together from several catalogs, each of which may know nothing or not answer. */
vi.mock("server-only", () => ({}));

const openLibrary = vi.fn<(url: string) => Promise<unknown>>();
const hardcover = vi.fn<(q: string) => Promise<SeriesResult[]>>();
const byAuthor = vi.fn<(name: string) => Promise<AuthorBook[]>>();
const learned = vi.fn<(books: AuthorBook[]) => AuthorBook[]>();
vi.mock("@/lib/open-library", () => ({ openLibraryJson: (url: string) => openLibrary(url) }));
vi.mock("@/lib/hardcover-search", () => ({ hardcoverSeriesSearch: (q: string) => hardcover(q) }));
vi.mock("@/lib/suggested-covers", () => ({ wearLibraryCovers: async () => {} }));
vi.mock("@/lib/authors", () => ({
  worksByAuthor: (name: string) => byAuthor(name),
  withWhatWeKnow: async (_db: unknown, _me: string, _by: string, books: AuthorBook[]) => learned(books),
}));

import { booksInSeries, searchSeries } from "./series";

const work = (n: number, title: string, series: string, place: string, author = "Frank Herbert") => ({
  key: `/works/OL${n}W`,
  title,
  author_name: [author],
  cover_i: n,
  language: ["eng"],
  series_name: [series],
  series_position: [place],
});
let rows: Record<string, unknown>[] = [];
const row = (title: string, series_name: string, series_position: number, authors = ["Martha Wells"], series_count: number | null = null) => ({
  title, authors, cover_url: null, published_year: 2017, page_count: 150, isbn13: null, open_library_id: null, subjects: [], series_name, series_position, series_count, comic_kind: null,
});
const db = () => {
  const q: Record<string, unknown> = {};
  for (const step of ["select", "is", "ilike", "order", "limit"]) q[step] = () => q;
  q.then = (done: (r: unknown) => unknown) => Promise.resolve({ data: rows, error: null }).then(done);
  return { from: () => q } as unknown as SupabaseClient;
};

beforeEach(() => {
  rows = [];
  vi.spyOn(console, "warn").mockImplementation(() => {});
  openLibrary.mockReset().mockResolvedValue({ docs: [] });
  hardcover.mockReset().mockResolvedValue([]);
  byAuthor.mockReset().mockResolvedValue([]);
  learned.mockReset().mockImplementation((books) => books);
});

describe("searchSeries", () => {
  it("leaves the last word open and lists a series with its author, size and first covers", async () => {
    openLibrary.mockResolvedValue({ docs: [work(1, "Dune", "Dune", "1"), work(2, "Dune Messiah", "Dune", "2"), work(6, "Chapterhouse", "Dune", "6"), work(9, "Dune 1-3", "Dune", "1-3")] });
    const [dune, ...rest] = await searchSeries(db(), "dune", "eng");
    expect(new URL(openLibrary.mock.calls[0][0]).searchParams.get("q")).toBe("series_name:(dune*)");
    expect([dune.name, dune.author, dune.count, dune.books.map((b) => b.title)]).toEqual(["Dune", "Frank Herbert", 6, ["Dune", "Dune Messiah", "Chapterhouse"]]);
    expect(rest).toEqual([]);
  });

  it("fills in from our own catalog and Hardcover, whatever isn't answering", async () => {
    openLibrary.mockRejectedValue(new Error("down"));
    rows = [row("All Systems Red", "The Murderbot Diaries", 1, undefined, 7), row("Artificial Condition", "The Murderbot Diaries", 2)];
    hardcover.mockResolvedValue([
      { key: "murderbotdiaries", name: "The Murderbot Diaries", author: "Martha Wells", count: 12, books: [] },
      { key: "murderbotshorts", name: "Murderbot Shorts", author: "Martha Wells", count: 3, books: [] },
    ]);
    // Our own count is of the books that are out.
    expect((await searchSeries(db(), "murderbot", "eng")).map((s) => [s.name, s.count])).toEqual([
      ["The Murderbot Diaries", 7],
      ["Murderbot Shorts", 3],
    ]);
  });

  it("asks nobody about one or two letters", async () => {
    expect(await searchSeries(db(), "du", "eng")).toEqual([]);
    expect(openLibrary).not.toHaveBeenCalled();
  });
});

describe("booksInSeries", () => {
  it("adds the author's books that turn out to be in it, in order", async () => {
    rows = [row("All Systems Red", "The Murderbot Diaries", 1)];
    byAuthor.mockResolvedValue([
      { title: "Network Effect", subtitle: null, authors: ["Martha Wells"], coverUrl: null, publishedYear: 2020, pageCount: null, isbn13: null, openLibraryId: "OL5W", googleBooksId: null },
      { title: "Witch King", subtitle: null, authors: ["Martha Wells"], coverUrl: null, publishedYear: 2023, pageCount: null, isbn13: null, openLibraryId: "OL6W", googleBooksId: null },
    ]);
    learned.mockImplementation((books) => books.map((b) => (b.title === "Network Effect" ? { ...b, seriesName: "Murderbot Diaries", seriesPosition: 5 } : b)));
    const found = await booksInSeries(db(), "me", "Murderbot Diaries", null, "eng");
    expect(byAuthor).toHaveBeenCalledWith("Martha Wells");
    expect([found.name, found.author, found.books.map((b) => [b.title, b.seriesPosition])]).toEqual([
      "The Murderbot Diaries",
      "Martha Wells",
      [
        ["All Systems Red", 1],
        ["Network Effect", 5],
      ],
    ]);
  });

  it("tells two series of one name apart by the author", async () => {
    openLibrary.mockResolvedValue({ docs: [work(1, "First", "Kings", "1", "Ann Vale"), work(2, "Other", "Kings", "1", "Bo Reed"), work(3, "Other Two", "Kings", "2", "Bo Reed")] });
    expect((await booksInSeries(db(), "me", "Kings", "Bo Reed", "eng")).books.map((b) => b.title)).toEqual(["Other", "Other Two"]);
  });

  it("fails only when nobody answered", async () => {
    openLibrary.mockRejectedValue(new Error("down"));
    await expect(booksInSeries(db(), "me", "Kings", null, "eng")).rejects.toThrow("down");
    rows = [row("First", "Kings", 1)];
    expect((await booksInSeries(db(), "me", "Kings", null, "eng")).books).toHaveLength(1);
  });
});

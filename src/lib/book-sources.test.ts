import type { SupabaseClient } from "@supabase/supabase-js";
import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/supabase/server", () => ({ createClient: async () => ({}) }));
const print = vi.fn<(book: unknown) => Promise<string | null | undefined>>();
vi.mock("@/lib/print-edition", () => ({ findPrintIsbn: (book: unknown) => print(book) }));

import { loadGetACopy } from "./book-sources";

const SOFT = "9780593135228";
const BOOK = {
  id: "b", title: "Project Hail Mary", authors: ["Andy Weir"], isbn13: "9780593135211", open_library_id: "OL21745884W", comic_kind: null as string | null,
  publishers: [], gutenberg_id: null, standard_ebooks_id: null, librivox_id: null, sources_checked_at: "2026-12-01", apple_books_id: null, apple_books_checked_at: "2026-12-01",
};
const database = (book: unknown) => {
  const query: Record<string, unknown> = { maybeSingle: async () => ({ data: book, error: null }) };
  for (const step of ["select", "eq"]) query[step] = () => query;
  return { from: () => query } as unknown as SupabaseClient;
};
const load = (options: Parameters<typeof loadGetACopy>[3], surface: "app_us" | "app" = "app_us", book: unknown = BOOK) => loadGetACopy(database(book), "b", surface, options);

beforeEach(() => print.mockReset().mockResolvedValue(SOFT));

describe("the print book on the card", () => {
  it("is there only for an app that asks for it, on the US store", async () => {
    const before = await load({});
    expect(before?.card?.groups.map((group) => group.key)).toEqual(["library", "audiobook", "ebook", "apps"]);
    expect(await load({ print: true }, "app")).toEqual(await load({}, "app"));
    expect(print).not.toHaveBeenCalled();

    const asked = await load({ print: true });
    expect(print).toHaveBeenCalledWith(expect.objectContaining({ title: BOOK.title, isbn13: BOOK.isbn13, open_library_id: BOOK.open_library_id }));
    expect(asked?.settled).toBe(true);
    expect(asked?.card?.groups.map((group) => group.key)).toEqual(["library", "print", "audiobook", "ebook", "apps"]);
    expect(asked?.card?.groups[1].links[0].url).toBe(`https://bookshop.org/book/${SOFT}`);
    expect({ ...asked?.card, groups: asked?.card?.groups.filter((group) => group.key !== "print") }).toEqual(before?.card);
  });

  it("is left out when there's none, and asked for again when nobody could say", async () => {
    print.mockResolvedValue(null);
    expect(await load({ print: true })).toEqual(await load({}));
    print.mockResolvedValue(undefined);
    expect(await load({ print: true })).toEqual({ ...(await load({})), settled: false });
  });

  it("isn't asked for about a comic", async () => {
    expect(await load({ print: true }, "app_us", { ...BOOK, comic_kind: "manga" })).toEqual({ card: null, settled: true });
    expect(print).not.toHaveBeenCalled();
  });
});

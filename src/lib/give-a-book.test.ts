import type { SupabaseClient } from "@supabase/supabase-js";
import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const print = vi.fn<(book: unknown) => Promise<string | null | undefined>>();
vi.mock("@/lib/print-edition", () => ({ findPrintIsbn: (book: unknown) => print(book) }));

import { loadGift } from "./give-a-book";

const PRIYA = { id: "p", username: "priya", display_name: "Priya Shah" };
const COPY = {
  status: "want_to_read",
  book: { id: "b", title: "The Lantern Keeper", authors: ["Mara Ellison"], isbn13: null, open_library_id: "OL1W", comic_kind: null, cover_url: null },
};

/** A database that answers each table's one-row read with the row given. */
function database(rows: Record<string, unknown>) {
  return {
    from: (table: string) => {
      const query: Record<string, unknown> = { maybeSingle: async () => ({ data: rows[table] ?? null, error: null }) };
      for (const step of ["select", "eq", "or"]) query[step] = () => query;
      return query;
    },
  } as unknown as SupabaseClient;
}

const load = (rows: Record<string, unknown>, viewer = "me") => loadGift(database(rows), viewer, "b", "priya");

describe("loadGift", () => {
  it("gives a friend's want-to-read book, by their first name", async () => {
    const gift = await load({ profiles: PRIYA, friendships: { id: "f" }, user_books: COPY });
    expect(gift?.friend).toEqual({ username: "priya", first_name: "Priya" });
    expect(gift?.book).toEqual({ id: "b", title: "The Lantern Keeper", authors: ["Mara Ellison"], cover_url: null });
    expect(gift?.choices).toHaveLength(3);
  });

  it("is nothing for someone who isn't a friend, a book you can't see there, or one they aren't waiting to read", async () => {
    expect(await load({ profiles: PRIYA, user_books: COPY })).toBeNull();
    expect(await load({ profiles: PRIYA, friendships: { id: "f" } })).toBeNull();
    expect(await load({ profiles: PRIYA, friendships: { id: "f" }, user_books: { ...COPY, status: "finished" } })).toBeNull();
    expect(await load({ friendships: { id: "f" }, user_books: COPY })).toBeNull();
    expect(await load({ profiles: PRIYA, friendships: { id: "f" }, user_books: COPY }, "p")).toBeNull();
  });
});

describe("loadGift, for an app that gives print books only", () => {
  const rows = { profiles: PRIYA, friendships: { id: "f" }, user_books: COPY };
  const ask = (surface: "app_us" | "app" = "app_us", from: Record<string, unknown> = rows) => loadGift(database(from), "me", "b", "priya", surface, { print: true });
  beforeEach(() => print.mockReset().mockResolvedValue("9780593135228"));

  it("has the print book's own page, or nothing when there's none", async () => {
    expect((await ask())?.choices.map((choice) => choice.url)).toEqual(["https://bookshop.org/book/9780593135228"]);
    expect(print).toHaveBeenCalledWith(expect.objectContaining({ title: "The Lantern Keeper", open_library_id: "OL1W" }));
    print.mockResolvedValue(null);
    expect(await ask()).toMatchObject({ friend: { first_name: "Priya" }, choices: [] });
  });

  it("says it doesn't know when nobody could say", async () => {
    print.mockResolvedValue(undefined);
    expect(await ask()).toBeUndefined();
  });

  it("looks for nothing outside the US, or for somebody who isn't a friend", async () => {
    expect((await ask("app"))?.choices).toEqual([]);
    expect(await ask("app_us", { profiles: PRIYA, user_books: COPY })).toBeNull();
    expect(print).not.toHaveBeenCalled();
  });

  it("is never looked for when the whole sheet is asked for", async () => {
    await load(rows);
    expect(print).not.toHaveBeenCalled();
  });
});

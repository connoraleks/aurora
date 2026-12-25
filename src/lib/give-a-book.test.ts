import type { SupabaseClient } from "@supabase/supabase-js";
import { describe, expect, it, vi } from "vitest";
import { loadGift } from "./give-a-book";

vi.mock("server-only", () => ({}));

const PRIYA = { id: "p", username: "priya", display_name: "Priya Shah" };
const COPY = {
  status: "want_to_read",
  book: { id: "b", title: "The Lantern Keeper", authors: ["Mara Ellison"], isbn13: null, comic_kind: null, cover_url: null },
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

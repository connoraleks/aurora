import "server-only";

import { createAdminClient } from "@/lib/supabase/admin";

type CatalogWrite =
  | "set_book_details"
  | "replace_book_description"
  | "set_book_subjects"
  | "set_book_sources"
  | "add_free_editions"
  | "set_book_apple_books"
  | "refresh_book_cover"
  | "set_comic_collects";

let warned = false;

/**
 * Saves a fact the website just looked up (a description, genres, where to get a copy) on
 * the book's catalog row, where every reader sees it. Readers can't call these functions
 * themselves: only the server does, with its own key, after doing the lookup. So pass only
 * what an outside catalog answered, never text from the request.
 *
 * Returns false when it wasn't saved (no SUPABASE_SECRET_KEY, or the database refused);
 * the page still shows what was found and the next visit looks it up again.
 */
export async function saveToCatalog(write: CatalogWrite, args: Record<string, unknown>): Promise<boolean> {
  return (await writeCatalog(write, args)).saved;
}

/** saveToCatalog, also handing back what the database function returned. */
export async function writeCatalog<T = unknown>(
  write: CatalogWrite,
  args: Record<string, unknown>,
): Promise<{ saved: boolean; data: T | null }> {
  const admin = createAdminClient();
  if (!admin) {
    if (!warned) console.warn("Book details aren't being saved: SUPABASE_SECRET_KEY is not set");
    warned = true;
    return { saved: false, data: null };
  }
  const { data, error } = await admin.rpc(write, args);
  if (error) console.warn(`${write} failed`, error.message);
  return { saved: !error, data: error ? null : (data as T) };
}

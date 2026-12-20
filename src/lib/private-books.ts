import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";

/**
 * The books (catalog ids) the reader keeps private. Empty before the private-books migration is
 * deployed, or if the lookup fails: then nothing is marked private yet anyway.
 */
export async function loadPrivateBookIds(supabase: SupabaseClient, userId: string): Promise<Set<string>> {
  try {
    const { data, error } = await supabase.from("user_books").select("book_id").eq("user_id", userId).eq("private", true);
    if (error) return new Set();
    return new Set(((data ?? []) as { book_id: string }[]).map((r) => r.book_id));
  } catch {
    return new Set();
  }
}

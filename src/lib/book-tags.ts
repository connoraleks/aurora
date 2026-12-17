import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { NO_TAGS, tagIndex, type TagIndex } from "@/domain/book-tags";

/**
 * The signed-in reader's own tags: each copy's tags and every tag they use. One request
 * (my_book_tags() answers in one row). Before the book tags migration is live, or on any
 * error, the reader simply has none, so a page never fails over its tags.
 */
export async function loadMyTags(supabase: SupabaseClient): Promise<TagIndex> {
  try {
    const { data, error } = await supabase.rpc("my_book_tags");
    if (error) return NO_TAGS;
    return tagIndex(data);
  } catch {
    return NO_TAGS;
  }
}

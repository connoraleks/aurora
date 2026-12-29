import "server-only";
import { cache } from "react";
import { parseSharedShelf, parseSharedShelves, type SharedShelf } from "@/domain/shelves";
import { createClient } from "@/lib/supabase/server";

/**
 * One shelf's page, for whoever may open it: its owner, the people who can see the owner's
 * library, and (once the owner made a link) anyone with its address, signed in or not. Null
 * when it isn't the caller's to open; a shelf that's gone and one that's "Only me" look the
 * same. The database leaves private books out for everyone but their reader (shelf_page()).
 */
export const getShelfPage = cache(async (shelfId: string): Promise<SharedShelf | null> => {
  const supabase = await createClient();
  const { data } = await supabase.rpc("shelf_page", { p_shelf: shelfId });
  return parseSharedShelf(data);
});

/** The shelves friends shared lately, newest first, each with its first covers (shelf_feed()). */
export async function getShelfFeed(friendIds: string[], limit = 20): Promise<SharedShelf[]> {
  if (friendIds.length === 0) return [];
  const supabase = await createClient();
  const { data } = await supabase.rpc("shelf_feed", { p_users: friendIds, p_days: 14, p_limit: limit });
  return parseSharedShelves(data);
}

import "server-only";
import { cache } from "react";
import {
  parseBorrowing,
  parseFreeBooks,
  parseFriendsLending,
  parseMyLending,
  type Borrowing,
  type FreeBook,
  type FriendCopy,
  type MyCopy,
} from "@/domain/lending";
import { createClient, getViewer } from "@/lib/supabase/server";

/*
 * The lending shelf's four reads, once per request each. All of them answer with nothing while
 * the migration isn't live yet, so no page waits on it.
 */

/** Your copies on the lending shelf or out with a friend, with who waits for each. */
export const getMyLending = cache(async (): Promise<MyCopy[]> => {
  if (!(await getViewer())) return [];
  const { data } = await (await createClient()).rpc("my_lending");
  return parseMyLending(data);
});

/** Friends' books you have, and the ones you've asked for. */
export const getMyBorrowing = cache(async (): Promise<Borrowing[]> => {
  if (!(await getViewer())) return [];
  const { data } = await (await createClient()).rpc("my_borrowing");
  return parseBorrowing(data);
});

/** What your friends would lend you: all of it, or only copies of one book (any edition). */
export const getFriendsLending = cache(async (bookId?: string): Promise<FriendCopy[]> => {
  if (!(await getViewer())) return [];
  const { data } = await (await createClient()).rpc("friends_lending", bookId ? { p_book: bookId } : {});
  return parseFriendsLending(data);
});

/** Public domain books with a free edition, the ones in your library first. */
export async function getFreeToShare(limit = 12): Promise<FreeBook[]> {
  if (!(await getViewer())) return [];
  const { data } = await (await createClient()).rpc("free_to_share", { p_limit: limit });
  return parseFreeBooks(data);
}

import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { canGive, giftChoices, printGift, type BookGift } from "@/domain/give-a-book";
import { referralIdsFrom, type ReferralContext } from "@/domain/referrals";
import { firstName } from "@/domain/words";
import { findPrintIsbn } from "@/lib/print-edition";

/** A friend's want-to-read book and the ways to give it to them. */
export interface GiftPage extends BookGift {
  friend: { username: string; first_name: string };
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
}

/**
 * The ways to give `username` this book, or null unless they are the viewer's friend and it
 * is on a want-to-read list the viewer may see. RLS leaves out a hidden shelf and a private
 * copy, so a guessed address says nothing about either. Writes nothing.
 *
 * `print` is for an app that gives printed books only: no choices when none is sold in the US, and
 * undefined when nobody could say.
 */
export async function loadGift(
  supabase: SupabaseClient,
  viewerId: string,
  bookId: string,
  username: string,
  surface: ReferralContext["surface"] = "web",
  { print = false }: { print?: boolean } = {},
): Promise<GiftPage | null | undefined> {
  const { data: friend, error } = await supabase
    .from("profiles")
    .select("id, username, display_name")
    .eq("username", username.toLowerCase())
    .maybeSingle<{ id: string; username: string; display_name: string }>();
  if (error) throw error;
  if (!friend || friend.id === viewerId) return null;

  const [friendship, copy] = await Promise.all([
    supabase
      .from("friendships")
      .select("id")
      .eq("status", "accepted")
      .or(`and(requester_id.eq.${viewerId},addressee_id.eq.${friend.id}),and(requester_id.eq.${friend.id},addressee_id.eq.${viewerId})`)
      .maybeSingle(),
    supabase
      .from("user_books")
      // Their cover, as on the bookcase this was opened from.
      .select("status, book:shown_book!inner(id, title, authors, isbn13, open_library_id, comic_kind, cover_url)")
      .eq("user_id", friend.id)
      .eq("book_id", bookId)
      .maybeSingle<{ status: string; book: GiftPage["book"] & { isbn13: string | null; open_library_id: string | null; comic_kind: string | null } }>(),
  ]);
  if (friendship.error) throw friendship.error;
  if (copy.error) throw copy.error;
  if (!friendship.data || !copy.data || !canGive(copy.data)) return null;

  const { id, title, authors, cover_url } = copy.data.book;
  const friendsName = firstName(friend.display_name);
  const referrals: ReferralContext = { ids: referralIdsFrom(process.env), surface };
  const printed = print && surface === "app_us" ? await findPrintIsbn(copy.data.book) : null;
  if (printed === undefined) return undefined;
  return {
    friend: { username: friend.username, first_name: friendsName },
    book: { id, title, authors, cover_url },
    ...(print ? printGift(printed, friendsName, referrals) : giftChoices(copy.data.book, friendsName, referrals)),
  };
}

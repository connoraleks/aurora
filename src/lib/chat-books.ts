import type { SupabaseClient } from "@supabase/supabase-js";
import { sharedBook, type ChatBook, type ChatMessage } from "@/domain/chat";
import { publicEnv } from "@/lib/env";
import { BOOK_CARD_COLUMNS } from "@/lib/reads";

/** A book shared in a chat, for its card: `mine` is where it stands in your own library. */
export interface SharedChatBook extends ChatBook {
  mine: { status: string; percent: number } | null;
}

/** Where a link to a book leads here: the live site, and this copy of it. */
export const bookSites = (): string[] => ["https://bookworms.live", publicEnv().NEXT_PUBLIC_SITE_URL];

/** The books these messages share, by the first link to one in each. */
export function sharedBookIds(messages: readonly Pick<ChatMessage, "body">[]): string[] {
  const sites = bookSites();
  return [...new Set(messages.flatMap((m) => (m.body && sharedBook(m.body, sites)?.id) || []))];
}

/** Their cards. A book you can't open isn't among them: its link stays a link. */
export async function loadSharedBooks(supabase: SupabaseClient, viewerId: string, ids: readonly string[]): Promise<SharedChatBook[]> {
  if (ids.length === 0) return [];
  const [books, mine] = await Promise.all([
    supabase.from("books").select(BOOK_CARD_COLUMNS).in("id", [...ids]).returns<ChatBook[]>(),
    supabase.from("user_books").select("book_id, status, progress_percent").eq("user_id", viewerId).in("book_id", [...ids]),
  ]);
  const copies = new Map((mine.data ?? []).map((c) => [c.book_id as string, { status: c.status as string, percent: Number(c.progress_percent ?? 0) }]));
  return (books.data ?? []).map((book) => ({ ...book, mine: copies.get(book.id) ?? null }));
}

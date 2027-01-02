import "server-only";
import { cache } from "react";
import { collapseQuoteSaves } from "@/domain/friend-feed";
import type { BookQuote, BookQuotes, ReaderQuote, ReaderQuotes } from "@/domain/quotes";
import { FRIEND_QUOTE_COLUMNS } from "@/lib/reads";
import { createClient } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

type Numeric = number | string | null;
const num = (v: Numeric) => (v == null ? null : Number(v));

/**
 * The Quotes section of a book page: yours, then friends' and clubmates' (book_quotes()).
 * The database leaves out quotes further on than the reader has got and only counts them.
 */
export const getBookQuotes = cache(async (bookId: string): Promise<BookQuotes> => {
  const supabase = await createClient();
  const { data } = await supabase.rpc("book_quotes", { p_book: bookId });
  const r = (data ?? {}) as {
    viewer?: BookQuotes["viewer"];
    quotes?: (Omit<BookQuote, "percent"> & { percent: Numeric })[];
    locked_count?: number;
    next_locked_percent?: Numeric;
  };
  return {
    viewer: r.viewer ?? "not_started",
    quotes: (r.quotes ?? []).map((q) => ({ ...q, percent: num(q.percent) })),
    lockedCount: r.locked_count ?? 0,
    nextLockedPercent: num(r.next_locked_percent ?? null),
  };
});

/** The Quotes row of a profile: pinned favourites first, then newest (reader_quotes()). */
export async function getReaderQuotes(userId: string, limit = 30): Promise<ReaderQuotes> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("reader_quotes", { p_user: userId, p_limit: limit });
  const r = (data ?? {}) as {
    quotes?: (Omit<ReaderQuote, "percent"> & { percent: Numeric })[];
    total?: number;
    locked_count?: number;
  };
  return {
    quotes: (r.quotes ?? []).map((q) => ({ ...q, percent: num(q.percent) })),
    total: r.total ?? 0,
    lockedCount: r.locked_count ?? 0,
  };
}

/** "Sam saved 2 quotes from Dune" in the friends feed. */
export interface QuoteFeedItem {
  /** The newest of that day's quotes. */
  id: string;
  created_at: string;
  count: number;
  user: { id: string; username: string; display_name: string; avatar_url: string | null };
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
}

/**
 * Quotes friends saved in the last two weeks, one row per friend, book and day. Only who,
 * when and which book are read, never the passage. The quotes policy decides which count:
 * "Only me" quotes never do, nor do quotes further on than the reader has got in that book.
 */
export async function getQuoteFeed(friendIds: string[], limit = 20): Promise<QuoteFeedItem[]> {
  if (friendIds.length === 0) return [];
  const [supabase, timeZone] = await Promise.all([createClient(), getViewerTimeZone()]);
  const since = new Date(Date.now() - 14 * 86_400_000).toISOString();
  const { data } = await supabase
    .from("quotes")
    .select(FRIEND_QUOTE_COLUMNS)
    .in("user_id", friendIds)
    .eq("visibility", "shelf")
    .gte("created_at", since)
    .order("created_at", { ascending: false })
    .limit(200);
  type Row = Pick<QuoteFeedItem, "id" | "created_at"> & { user: QuoteFeedItem["user"] | null; book: QuoteFeedItem["book"] | null };
  return collapseQuoteSaves((data ?? []) as unknown as Row[], timeZone, limit).flatMap(({ latest, count }) =>
    latest.user && latest.book ? [{ id: latest.id, created_at: latest.created_at, count, user: latest.user, book: latest.book }] : [],
  );
}

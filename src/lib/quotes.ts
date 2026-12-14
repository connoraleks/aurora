import "server-only";
import { cache } from "react";
import type { BookQuote, BookQuotes, ReaderQuote, ReaderQuotes } from "@/domain/quotes";
import { createClient } from "@/lib/supabase/server";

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

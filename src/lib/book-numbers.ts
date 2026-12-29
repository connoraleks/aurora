import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import {
  bookNumbers,
  finishedBooks,
  numbersTeaser,
  pickScope,
  type BookNumbers,
  type NumbersBook,
  type NumbersCopy,
  type NumbersTeaser,
} from "@/domain/book-numbers";
import { dayKey } from "@/domain/days";

/**
 * A finished copy and its book, as lean as the numbers need. Through profile_shelf(), like a
 * profile's bookcase: the rows the viewer may see (never somebody else's private book), with
 * the days blanked for a reader who keeps them to themselves. The cover is the reader's own
 * (shown_book).
 */
const COLUMNS =
  "format, total_pages, total_seconds, rating, finished_on, own_genre, book:shown_book!inner(id, title, authors, published_year, page_count, cover_url, comic_kind, subjects)";

type Row = Omit<NumbersCopy, "status" | "genre"> & { own_genre: string | null };

// The Data API answers with at most 1,000 rows, so a long-time reader's books come in pages.
const PAGE_SIZE = 1_000;
const MAX_BOOKS = 10_000;

/** Every book a reader finished that the viewer may see. Single comic issues stay out, as they do for the yearly goal. */
export async function loadFinishedBooks(supabase: SupabaseClient, readerId: string): Promise<NumbersBook[]> {
  const books: NumbersBook[] = [];
  for (let from = 0; from < MAX_BOOKS; from += PAGE_SIZE) {
    const { data, error } = await supabase
      .rpc("profile_shelf", { p_user: readerId })
      .select(COLUMNS)
      .eq("status", "finished")
      .order("id")
      .range(from, from + PAGE_SIZE - 1);
    if (error) throw error;
    const rows = (data ?? []) as unknown as Row[];
    books.push(
      ...finishedBooks(rows.map(({ own_genre, ...row }) => ({ ...row, status: "finished", genre: own_genre }))),
    );
    if (rows.length < PAGE_SIZE) break;
  }
  return books;
}

export interface ReaderNumbers {
  numbers: BookNumbers;
  teaser: NumbersTeaser | null;
  /** False for a reader who keeps their reading days to themselves: all time is all there is. */
  datesShown: boolean;
}

/**
 * A reader's books in numbers, for whoever is asking: yours, or those of somebody whose
 * library you can see. Null when you can't. `asked` is the scope from the link ("all", "2025").
 */
export async function loadBookNumbers(
  supabase: SupabaseClient,
  viewerId: string,
  readerId: string,
  asked: string | null | undefined,
  timeZone: string,
  now: Date = new Date(),
): Promise<ReaderNumbers | null> {
  const mine = viewerId === readerId;
  const [books, access, bookcase] = await Promise.all([
    loadFinishedBooks(supabase, readerId),
    mine ? null : supabase.rpc("profile_access", { p_user: readerId }).maybeSingle<{ can_see_shelf: boolean }>(),
    mine ? null : supabase.rpc("profile_bookcase", { p_user: readerId }).maybeSingle<{ show_dates: boolean | null }>(),
  ]);
  // A failed read is an error to show, never "you can't see this" and never somebody's hidden days shown.
  if (access?.error) throw access.error;
  if (bookcase?.error) throw bookcase.error;
  if (!mine && !access?.data?.can_see_shelf) return null;
  const numbers = bookNumbers(books, pickScope(asked, books, Number(dayKey(now, timeZone).slice(0, 4))));
  return { numbers, teaser: numbersTeaser(numbers), datesShown: mine || bookcase?.data?.show_dates !== false };
}

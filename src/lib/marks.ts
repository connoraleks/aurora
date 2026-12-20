import "server-only";
import { cache } from "react";
import type { BookMark } from "@/domain/marks";
import { createClient } from "@/lib/supabase/server";

/**
 * "Your highlights" on a book page: the signed-in reader's own highlights from this book
 * (any edition), in book order (my_book_marks()). Nobody else's ever come back.
 */
export const getBookMarks = cache(async (bookId: string): Promise<BookMark[]> => {
  const supabase = await createClient();
  const { data } = await supabase.rpc("my_book_marks", { p_book: bookId });
  return Array.isArray(data) ? (data as BookMark[]) : [];
});

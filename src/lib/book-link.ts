import "server-only";

import { cache } from "react";
import { bookIdFromPath } from "@/lib/link-preview";
import { createClient } from "@/lib/supabase/server";

/** What anyone with a shared book link may see: the catalog's facts, nothing about readers. */
export interface LinkedBook {
  id: string;
  title: string;
  authors: string[];
  coverUrl: string | null;
}

/** The book behind a shared link (/books/<id>), signed in or not; null when there's no such book. */
export const getLinkedBook = cache(async (bookId: string): Promise<LinkedBook | null> => {
  const id = bookIdFromPath(`/books/${bookId}`);
  if (!id) return null;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("book_link_preview", { p_book_id: id });
  if (error) throw new Error("The shared book couldn't be read", { cause: error });
  const book = (data as { title: string; authors: string[] | null; cover_url: string | null }[] | null)?.[0];
  return book ? { id, title: book.title, authors: book.authors ?? [], coverUrl: book.cover_url } : null;
});

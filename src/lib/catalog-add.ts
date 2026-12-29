import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";

/**
 * A search result on its way into the catalog. Every way of adding a book (your shelf, a
 * club's list, a favorite, a club's library) checks it and saves it here, so each lands on the
 * one entry the book has (upsert_book).
 */

export const httpsOrNull = z
  .string()
  .nullish()
  .transform((url) => (url && /^https:\/\//.test(url) ? url.slice(0, 1000) : null));

/** The iPhone app leaves empty fields out instead of sending null. */
const orNull = <T>(value: T | null | undefined): T | null => value ?? null;

export const candidateSchema = z.object({
  title: z.string().trim().min(1).max(500),
  subtitle: z.string().trim().max(500).nullish().transform(orNull),
  authors: z.array(z.string().trim().min(1).max(200)).max(10),
  coverUrl: httpsOrNull,
  publishedYear: z.number().int().min(1).max(3000).nullish().transform(orNull),
  pageCount: z.number().int().min(1).max(50_000).nullish().transform(orNull),
  isbn13: z.string().regex(/^\d{13}$/).nullish().transform(orNull),
  openLibraryId: z.string().max(40).nullish().transform(orNull),
  googleBooksId: z.string().max(40).nullish().transform(orNull),
});

export type Candidate = z.infer<typeof candidateSchema>;

/** The catalog's id for this book: the entry it already has, or a new one. Null when it couldn't be saved. */
export async function upsertCandidate(supabase: SupabaseClient, c: Candidate): Promise<string | null> {
  const { data, error } = await supabase.rpc("upsert_book", {
    p_title: c.title,
    p_authors: c.authors,
    p_subtitle: c.subtitle,
    p_cover_url: c.coverUrl,
    p_published_year: c.publishedYear,
    p_page_count: c.pageCount,
    p_isbn13: c.isbn13,
    p_open_library_id: c.openLibraryId,
    p_google_books_id: c.googleBooksId,
  });
  return error || !data ? null : (data as string);
}

/**
 * The catalog id a form names: the one it came with (`bookId`), else found or created from
 * the details of a search result (`candidate`, as JSON). Null when it names neither.
 */
export async function bookIdFromForm(supabase: SupabaseClient, formData: FormData): Promise<string | null> {
  const id = z.uuid().safeParse(formData.get("bookId"));
  if (id.success) return id.data;
  let json: unknown;
  try {
    json = JSON.parse(String(formData.get("candidate") ?? ""));
  } catch {
    return null;
  }
  const c = candidateSchema.safeParse(json);
  if (!c.success) return null;
  return upsertCandidate(supabase, c.data);
}

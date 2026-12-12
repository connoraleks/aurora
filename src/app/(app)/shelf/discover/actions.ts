"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient, getViewer } from "@/lib/supabase/server";

const httpsOrNull = z
  .string()
  .nullable()
  .transform((url) => (url && /^https:\/\//.test(url) ? url.slice(0, 1000) : null));

const candidateSchema = z.object({
  title: z.string().trim().min(1).max(500),
  subtitle: z.string().trim().max(500).nullable(),
  authors: z.array(z.string().trim().min(1).max(200)).max(10),
  coverUrl: httpsOrNull,
  publishedYear: z.number().int().min(1).max(3000).nullable(),
  pageCount: z.number().int().min(1).max(50_000).nullable(),
  isbn13: z
    .string()
    .regex(/^\d{13}$/)
    .nullable(),
  openLibraryId: z.string().max(40).nullable(),
  googleBooksId: z.string().max(40).nullable(),
});

/** The catalog id for a suggestion: the one it came with, else found or created from its details. */
async function bookIdFor(formData: FormData): Promise<string | null> {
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
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("upsert_book", {
    p_title: c.data.title,
    p_authors: c.data.authors,
    p_subtitle: c.data.subtitle,
    p_cover_url: c.data.coverUrl,
    p_published_year: c.data.publishedYear,
    p_page_count: c.data.pageCount,
    p_isbn13: c.data.isbn13,
    p_open_library_id: c.data.openLibraryId,
    p_google_books_id: c.data.googleBooksId,
  });
  return error || !data ? null : (data as string);
}

/** "Want to read": puts the suggestion on the reader's shelf. */
export async function wantToReadAction(formData: FormData) {
  const viewer = await getViewer();
  if (!viewer) return;
  const bookId = await bookIdFor(formData);
  if (!bookId) return;
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count").eq("id", bookId).maybeSingle();
  await supabase
    .from("user_books")
    .upsert(
      { book_id: bookId, status: "want_to_read", total_pages: book?.page_count ?? null },
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    );
  revalidatePath("/shelf/discover");
  revalidatePath("/shelf");
  revalidatePath("/home");
}

const dismissSchema = z.object({
  key: z
    .string()
    .regex(/^(ol|tx):/)
    .max(300),
  title: z.string().max(500),
  authors: z.array(z.string().max(200)).max(10),
});

/** "Not for me": this suggestion never comes back, and two from one author mute them. */
export async function dismissSuggestionAction(formData: FormData) {
  let authors: unknown = [];
  try {
    authors = JSON.parse(String(formData.get("authors") ?? "[]"));
  } catch {
    authors = [];
  }
  const parsed = dismissSchema.safeParse({ key: formData.get("key"), title: formData.get("title") ?? "", authors });
  if (!parsed.success) return;
  const supabase = await createClient();
  await supabase
    .from("discovery_dismissals")
    .upsert(
      { item_key: parsed.data.key, title: parsed.data.title || null, authors: parsed.data.authors },
      { onConflict: "user_id,item_key", ignoreDuplicates: true },
    );
  revalidatePath("/shelf/discover");
  revalidatePath("/home");
}

/** Opens a suggestion's book page, adding it to the catalog first if it's new to Book Worms. */
export async function openSuggestionAction(formData: FormData) {
  const bookId = await bookIdFor(formData);
  if (!bookId) return;
  redirect(`/books/${bookId}`);
}

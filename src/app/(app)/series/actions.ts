"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { ADD_REST_MOST } from "@/domain/series-search";
import { candidateSchema, upsertCandidate } from "@/lib/catalog-add";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

/** How many books are looked up or made at a time. */
const AT_ONCE = 6;

/**
 * "Add the other 5 books" on a series' page: all of them on Want to read. One you have already
 * stays where it is. `added` is how many went in; the ones that couldn't be saved are left out.
 */
export async function addSeriesBooksAction(formData: FormData): Promise<{ error?: string; added?: number }> {
  const failed = { error: "Couldn't add them. Try again." };
  let json: unknown;
  try {
    json = JSON.parse(String(formData.get("candidates") ?? "[]"));
  } catch {
    return failed;
  }
  const books = z.array(candidateSchema).min(1).max(ADD_REST_MOST).safeParse(json);
  if (!books.success || !(await getViewer())) return failed;
  const supabase = await createClient();
  const ids = new Set<string>();
  for (let from = 0; from < books.data.length; from += AT_ONCE) {
    for (const id of await Promise.all(books.data.slice(from, from + AT_ONCE).map((c) => upsertCandidate(supabase, c)))) if (id) ids.add(id);
  }
  if (!ids.size) return failed;
  const { data: known } = await supabase.from("books").select("id, page_count").in("id", [...ids]);
  const { data: added, error } = await supabase
    .from("user_books")
    .upsert(
      (known ?? []).map((b) => ({ book_id: b.id, status: "want_to_read", total_pages: b.page_count ?? null })),
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    )
    .select("id");
  if (error || !known?.length) return failed;
  revalidatePath("/shelf");
  revalidatePath("/home");
  revalidatePath("/(app)/series/[name]", "page");
  await Promise.all((added ?? []).map(() => trackUsage("Book.added", { "Book.status": "want_to_read", "Book.via": "series", "Book.kind": "book" })));
  return { added: added?.length ?? 0 };
}

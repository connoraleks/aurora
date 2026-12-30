import "server-only";

import { after } from "next/server";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { BookCandidate } from "@/domain/book-search";
import { pickWantedCovers } from "@/lib/covers";
import { isWorkId, keptWorkCovers, wantWorkCovers } from "@/lib/work-covers";

/** Picking goes on this long after the page is sent; the ten-minute job does the rest. */
const PICK_MS = 20_000;
/** Works asked about in one request: the address would get too long past this. */
const AT_ONCE = 100;

interface CatalogCover {
  id: string;
  open_library_id: string | null;
  cover_url: string | null;
  cover_checked_at: string | null;
  merged_into: string | null;
}

async function catalogRows(supabase: SupabaseClient, column: "id" | "open_library_id", values: string[]): Promise<CatalogCover[]> {
  const pages = Array.from({ length: Math.ceil(values.length / AT_ONCE) }, (_, i) => values.slice(i * AT_ONCE, (i + 1) * AT_ONCE));
  const found = await Promise.all(
    pages.map(async (page) => {
      const { data, error } = await supabase
        .from("books")
        .select("id, open_library_id, cover_url, cover_checked_at, merged_into")
        .in(column, page);
      if (error) console.warn("Suggested covers: reading the catalog failed", error.message);
      return (data ?? []) as CatalogCover[];
    }),
  );
  return found.flat();
}

/** The covers of works that Book Worms has and has checked, by work: what adding one gives you. */
async function catalogCovers(supabase: SupabaseClient, works: string[]): Promise<Map<string, string>> {
  const rows = await catalogRows(supabase, "open_library_id", works);
  // An entry that was joined to another leads to the one that was kept.
  const kept = new Map((await catalogRows(supabase, "id", rows.flatMap((b) => b.merged_into ?? []))).map((b) => [b.id, b]));
  const covers = new Map<string, string>();
  for (const b of rows) {
    const book = b.merged_into ? kept.get(b.merged_into) : b;
    if (b.open_library_id && book?.cover_url && book.cover_checked_at) covers.set(b.open_library_id, book.cover_url);
  }
  return covers;
}

/**
 * Gives suggested books, in place, the cover they would have once added, so a suggestion and
 * your library always agree. Every list of books somebody doesn't have goes through here last,
 * the first ones on screen first.
 *
 * That cover is the catalog's, when Book Worms has checked the book already, else the pick
 * kept for the work. A book with neither shows its best edition's cover for now (from the
 * search) and is looked up once the page is sent, for the next time anyone sees it. Not with
 * `lookUp: false`: search-as-you-type passes too many books by for that.
 *
 * Never fails: at worst the covers stay as they were.
 */
export async function wearLibraryCovers(
  supabase: SupabaseClient,
  books: BookCandidate[],
  lang: string,
  { lookUp = true }: { lookUp?: boolean } = {},
): Promise<void> {
  const works = [...new Set(books.map((b) => b.openLibraryId).filter(isWorkId))];
  if (works.length === 0) return;
  try {
    const [catalog, kept] = await Promise.all([catalogCovers(supabase, works), keptWorkCovers(works, lang)]);
    const titles = new Map<string, string>();
    for (const b of books) {
      const id = b.openLibraryId;
      if (!isWorkId(id)) continue;
      const cover = catalog.get(id) ?? kept.get(id)?.coverUrl;
      if (cover) b.coverUrl = cover;
      else if (!kept.has(id) && b.title) titles.set(id, b.title);
    }
    if (!lookUp || titles.size === 0) return;
    const wanted = [...titles].map(([workId, title]) => ({ workId, lang, title }));
    after(async () => {
      await wantWorkCovers(wanted);
      await pickWantedCovers({ works: wanted.map((w) => w.workId), lang, budgetMs: PICK_MS });
    });
  } catch (error) {
    console.warn("Suggested covers failed", error);
  }
}

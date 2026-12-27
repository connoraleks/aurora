import "server-only";

import { createAdminClient } from "@/lib/supabase/admin";

/**
 * The cover check's answers for books that are only suggested so far (table work_covers), one
 * for each Open Library work and language, shared by every reader. A book that was added has
 * its cover on its own row; until then a suggestion shows this one, and the check of the added
 * book takes it over (src/lib/covers.ts), so the cover you saw is the one you get.
 *
 * Only reads and writes here. What to show is src/lib/suggested-covers.ts, how a cover is
 * picked src/lib/covers.ts. Without the server's key nothing is kept and suggestions show the
 * edition the search gave.
 */

export interface KeptCover {
  /** Null when no edition's cover was safe to pick. */
  coverUrl: string | null;
  workTitle: string | null;
  /** The title in this language, when the work's own is in another. */
  localTitle: string | null;
}

export interface WantedCover {
  workId: string;
  lang: string;
  title: string;
}

export const isWorkId = (id: string | null | undefined): id is string => !!id && /^OL\d{1,12}W$/.test(id);

/** A work with no usable cover gets another look after this long: new books get theirs late. */
const RETRY_MS = 30 * 86_400_000;
/** Ids asked about at once, so the address of the request stays short enough. */
const AT_ONCE = 100;

/** The answers there are, by work. A work without one isn't in the map. */
export async function keptWorkCovers(works: string[], lang: string): Promise<Map<string, KeptCover>> {
  const kept = new Map<string, KeptCover>();
  const admin = createAdminClient();
  const ids = [...new Set(works)];
  if (!admin || ids.length === 0) return kept;
  const pages = Array.from({ length: Math.ceil(ids.length / AT_ONCE) }, (_, i) => ids.slice(i * AT_ONCE, (i + 1) * AT_ONCE));
  await Promise.all(
    pages.map(async (page) => {
      const { data, error } = await admin
        .from("work_covers")
        .select("open_library_id, cover_url, work_title, local_title, checked_at")
        .eq("lang", lang)
        .in("open_library_id", page)
        .not("checked_at", "is", null);
      if (error) console.warn("Suggested covers: reading failed", error.message);
      for (const r of data ?? []) {
        if (!r.cover_url && Date.parse(r.checked_at as string) < Date.now() - RETRY_MS) continue;
        kept.set(r.open_library_id as string, {
          coverUrl: r.cover_url as string | null,
          workTitle: r.work_title as string | null,
          localTitle: r.local_title as string | null,
        });
      }
    }),
  );
  return kept;
}

/** Puts works in line to have their cover picked. One that is in line, or has an answer, stays as it is. */
export async function wantWorkCovers(wanted: WantedCover[]): Promise<void> {
  const admin = createAdminClient();
  if (!admin || wanted.length === 0) return;
  const { error } = await admin
    .from("work_covers")
    .upsert(
      wanted.map((w) => ({ open_library_id: w.workId, lang: w.lang, title: w.title.slice(0, 500) })),
      { onConflict: "open_library_id,lang", ignoreDuplicates: true },
    );
  if (error) console.warn("Suggested covers: queueing failed", error.message);
}

/** What waits for a pick: these works in this order, or whichever waited longest. */
export async function wantedWorkCovers({ works, lang }: { works?: string[]; lang?: string }): Promise<WantedCover[]> {
  const admin = createAdminClient();
  if (!admin) return [];
  let query = admin
    .from("work_covers")
    .select("open_library_id, lang, title")
    .or(`checked_at.is.null,and(cover_url.is.null,checked_at.lt.${new Date(Date.now() - RETRY_MS).toISOString()})`)
    .order("checked_at", { ascending: true, nullsFirst: true })
    .order("wanted_at", { ascending: true })
    .limit(AT_ONCE);
  if (works) query = query.in("open_library_id", works.slice(0, AT_ONCE));
  if (lang) query = query.eq("lang", lang);
  const { data, error } = await query;
  if (error) console.warn("Suggested covers: reading the line failed", error.message);
  const rows = (data ?? []).map((r) => ({ workId: r.open_library_id as string, lang: r.lang as string, title: r.title as string }));
  return works ? rows.sort((a, b) => works.indexOf(a.workId) - works.indexOf(b.workId)) : rows;
}

/** Keeps a pick for everybody. Throws when it couldn't be saved. */
export async function keepWorkCover({ workId, lang }: WantedCover, pick: KeptCover): Promise<void> {
  const { error } = await createAdminClient()!
    .from("work_covers")
    .update({
      cover_url: pick.coverUrl,
      work_title: pick.workTitle?.slice(0, 500) ?? null,
      local_title: pick.localTitle?.slice(0, 500) ?? null,
      checked_at: new Date().toISOString(),
    })
    .eq("open_library_id", workId)
    .eq("lang", lang);
  if (error) throw new Error(error.message);
}

/** Back of the line, after a lookup that failed. */
export async function putOffWorkCover({ workId, lang }: WantedCover): Promise<void> {
  await createAdminClient()!
    .from("work_covers")
    .update({ wanted_at: new Date().toISOString() })
    .eq("open_library_id", workId)
    .eq("lang", lang);
}

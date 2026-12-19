import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { issuesThrough, type CollectsProgress, type ComicIssue, type ComicSeries, type SeriesAddStatus } from "@/domain/comics";
import { saveToCatalog } from "@/lib/catalog-writes";
import { allSeriesIssues, comicIssue } from "@/lib/metron";

/** Save a Metron issue in the shared catalog (de-duplicated by its Metron id); its book id. */
export async function saveComicIssue(supabase: SupabaseClient, issue: ComicIssue): Promise<string | null> {
  const { data, error } = await supabase.rpc("upsert_comic", {
    p_title: issue.title,
    p_kind: issue.kind,
    p_metron_id: issue.metronId,
    p_metron_series_id: issue.metronSeriesId,
    p_series_name: issue.seriesName,
    p_issue_number: issue.number,
    p_series_position: issue.position,
    p_series_count: null,
    p_authors: issue.authors,
    p_cover_url: issue.coverUrl,
    p_published_year: issue.publishedYear,
    p_page_count: issue.pageCount,
    p_isbn13: issue.isbn13,
  });
  if (error || !data) return null;
  return data as string;
}

/**
 * Add one issue from Metron: looks up its details first (pages, writers, and for a trade the
 * issues it reprints), falling back to what the list showed if that fails. Returns the book
 * id, page count, and for a trade how many of its issues the reader already read.
 */
export async function addComicIssue(
  supabase: SupabaseClient,
  listed: ComicIssue,
  userId: string,
): Promise<{ bookId: string; pageCount: number | null; collects: CollectsProgress | null } | null> {
  let issue = listed;
  try {
    const detail = await comicIssue(listed.metronId, listed.kind);
    if (detail) issue = { ...detail, seriesName: listed.seriesName, title: listed.title, coverUrl: detail.coverUrl ?? listed.coverUrl };
  } catch {
    // Keep the list's details.
  }
  const bookId = await saveComicIssue(supabase, issue);
  if (!bookId) return null;
  let collects: CollectsProgress | null = null;
  if (issue.collects) {
    // Shared catalog text, so the server saves it with its own key: what Metron answered,
    // never text from the request. Fills only once per trade.
    await saveToCatalog("set_comic_collects", { p_book: bookId, p_metron_ids: issue.collects.metronIds, p_label: issue.collects.label });
    collects = await collectsProgress(supabase, userId, issue.collects.metronIds, issue.collects.label);
  }
  return { bookId, pageCount: issue.pageCount, collects };
}

/** Of these Metron issues, how many the reader has marked read. */
export async function collectsProgress(
  supabase: SupabaseClient,
  userId: string,
  metronIds: readonly string[],
  label: string,
): Promise<CollectsProgress> {
  const { data } = await supabase
    .from("user_books")
    .select("book_id, books!inner(metron_id)")
    .eq("user_id", userId)
    .eq("status", "finished")
    .in("books.metron_id", metronIds.slice(0, 300));
  return { label, total: metronIds.length, read: data?.length ?? 0 };
}

/**
 * Which of these issues a trade on the reader's shelf already collects: Metron issue id →
 * the trade's title. Empty when none do (or before the migration is live).
 */
export async function tradesCollecting(supabase: SupabaseClient, userId: string, metronIds: readonly string[]): Promise<Record<string, string>> {
  if (metronIds.length === 0) return {};
  const { data, error } = await supabase
    .from("user_books")
    .select("books!inner(title, collects_metron_ids)")
    .eq("user_id", userId)
    .overlaps("books.collects_metron_ids", metronIds.slice(0, 300));
  if (error || !data) return {};
  const wanted = new Set(metronIds);
  const out: Record<string, string> = {};
  for (const row of data as unknown as { books: { title: string; collects_metron_ids: string[] | null } }[]) {
    for (const id of row.books.collects_metron_ids ?? []) if (wanted.has(id) && !out[id]) out[id] = row.books.title;
  }
  return out;
}

/**
 * Add a run to the reader's library in one step: every issue of the series (or every issue
 * numbered up to `through`) goes on the shelf, as read (on `finishedOn`, or no date) or as
 * Want to read. Issues already on the shelf stay as they are. `added` counts the issues that
 * changed; `issues` how many the series had.
 */
export async function addSeries(
  supabase: SupabaseClient,
  series: Pick<ComicSeries, "metronSeriesId" | "name" | "kind">,
  options: { through: number | null; status: SeriesAddStatus; finishedOn: string | null },
): Promise<{ added: number; issues: number }> {
  const all = await allSeriesIssues(series);
  const issues = options.through == null ? all : issuesThrough(all, options.through);
  const ids: string[] = [];
  for (let i = 0; i < issues.length; i += 20) {
    const saved = await Promise.all(issues.slice(i, i + 20).map((issue) => saveComicIssue(supabase, issue)));
    ids.push(...saved.filter((id): id is string => !!id));
  }
  if (ids.length === 0) return { added: 0, issues: 0 };
  if (options.status === "want_to_read") {
    const { data, error } = await supabase
      .from("user_books")
      .upsert(
        ids.map((book_id) => ({ book_id, status: "want_to_read" as const })),
        { onConflict: "user_id,book_id", ignoreDuplicates: true },
      )
      .select("id");
    if (error) throw error;
    return { added: data?.length ?? 0, issues: ids.length };
  }
  const { data, error } = await supabase.rpc("mark_books_read", { p_books: ids, p_finished_on: options.finishedOn });
  if (error) throw error;
  return { added: (data as number) ?? 0, issues: ids.length };
}

/**
 * Catch up on a run: every issue of the series numbered up to `through` goes on the
 * reader's shelf as read (on `finishedOn`, or no date). Issues already read stay as they are.
 */
export async function catchUpSeries(
  supabase: SupabaseClient,
  series: Pick<ComicSeries, "metronSeriesId" | "name" | "kind">,
  through: number,
  finishedOn: string | null,
): Promise<{ marked: number; issues: number }> {
  const { added, issues } = await addSeries(supabase, series, { through, status: "finished", finishedOn });
  return { marked: added, issues };
}


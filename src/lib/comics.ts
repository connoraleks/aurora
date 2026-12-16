import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { issuesThrough, type ComicIssue, type ComicSeries, type SeriesAddStatus } from "@/domain/comics";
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
 * Add one issue from Metron: looks up its details first (pages, writers), falling back to
 * what the list showed if that fails. Returns the book id and page count.
 */
export async function addComicIssue(
  supabase: SupabaseClient,
  listed: ComicIssue,
): Promise<{ bookId: string; pageCount: number | null } | null> {
  let issue = listed;
  try {
    const detail = await comicIssue(listed.metronId, listed.kind);
    if (detail) issue = { ...detail, seriesName: listed.seriesName, title: listed.title, coverUrl: detail.coverUrl ?? listed.coverUrl };
  } catch {
    // Keep the list's details.
  }
  const bookId = await saveComicIssue(supabase, issue);
  return bookId ? { bookId, pageCount: issue.pageCount } : null;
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


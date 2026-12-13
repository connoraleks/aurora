import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { sharedSeries, stackName, type BookcaseEntry } from "@/domain/bookcase";
import { fillBookSeries } from "@/lib/book-series";
import { withSeriesFixes } from "@/lib/data";

type Member = BookcaseEntry & { id: string; book_id: string; stack_id: string };

/**
 * A reader's stacks' names by id. A stack they haven't renamed (auto_name) is named after its
 * books: the series they share, else the author, else "Stack". When its books share no known
 * series, their series is looked up once (Hardcover) first. A name that changed is saved, so
 * every app version shows it. Used by the Library page and GET /api/v1/stacks (iPhone).
 */
export async function nameStacks(supabase: SupabaseClient, userId: string): Promise<Record<string, string>> {
  type StackRow = { id: string; name: string; auto_name?: boolean };
  const withAuto = await supabase.from("book_stacks").select("id, name, auto_name").eq("user_id", userId);
  let stacks = withAuto.data as StackRow[] | null;
  if (withAuto.error) {
    // Before the auto_name column exists: stored names only.
    const plain = await supabase.from("book_stacks").select("id, name").eq("user_id", userId);
    if (plain.error) return {};
    stacks = plain.data as StackRow[];
  }
  stacks ??= [];
  const names: Record<string, string> = Object.fromEntries(stacks.map((r) => [r.id, r.name]));
  const autos = stacks.filter((s) => s.auto_name).map((s) => s.id);
  if (!autos.length) return names;
  try {
    const members = async () => {
      const { data } = await supabase
        .from("user_books")
        .select("id, book_id, stack_id, status, rating, finished_on, updated_at, book:books!inner(title, authors, series_name, series_position, series_count)")
        .eq("user_id", userId)
        .in("stack_id", autos);
      const rows = await withSeriesFixes(supabase, userId, (data ?? []) as unknown as Member[]);
      const by = new Map<string, Member[]>();
      for (const r of rows) by.set(r.stack_id, [...(by.get(r.stack_id) ?? []), r]);
      return by;
    };
    let by = await members();
    const unknown = [...by.values()].filter((rows) => rows.length > 1 && !sharedSeries(rows)).flat();
    if (unknown.length && (await fillBookSeries(unknown.map((r) => r.book_id))) > 0) by = await members();
    await Promise.all(
      [...by.entries()].map(async ([id, rows]) => {
        if (rows.length < 2) return;
        const name = stackName(rows).slice(0, 60);
        if (name === names[id]) return;
        names[id] = name;
        await supabase.from("book_stacks").update({ name }).eq("id", id).eq("auto_name", true);
      }),
    );
  } catch (error) {
    console.warn("Naming stacks failed", (error as Error).message);
  }
  return names;
}

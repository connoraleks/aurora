import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { sharedSeries, stackName, type BookcaseEntry } from "@/domain/bookcase";
import { fillBookSeries } from "@/lib/book-series";

type Member = BookcaseEntry & { id: string; book_id: string; stack_id: string };

/**
 * A reader's stacks' names by id. A stack they haven't renamed (auto_name) is named after its
 * books: the series they share, else the author, else "Stack". When its books share no known
 * series, their series is looked up once (Hardcover) first. A name that changed is saved, so
 * every app version shows it. Used by the Library page and GET /api/v1/stacks (iPhone).
 */
export async function nameStacks(supabase: SupabaseClient, userId: string): Promise<Record<string, string>> {
  type StackRow = { id: string; name: string; auto_name?: boolean };
  type MemberRow = Member & { own_series_name: string | null; own_series_position: number | string | null };
  // Stacked books with the reader's own series fix, grouped by stack. One query; asked for
  // together with the stacks so the Library doesn't wait for one and then the other.
  const members = async () => {
    const { data } = await supabase
      .from("user_books")
      .select(
        "id, book_id, stack_id, status, rating, finished_on, updated_at, own_series_name, own_series_position, book:books!inner(title, authors, series_name, series_position, series_count)",
      )
      .eq("user_id", userId)
      .not("stack_id", "is", null);
    const by = new Map<string, Member[]>();
    for (const { own_series_name, own_series_position, ...row } of (data ?? []) as unknown as MemberRow[]) {
      const member: Member =
        own_series_name != null
          ? { ...row, series_name: own_series_name, series_position: own_series_position == null ? null : Number(own_series_position) }
          : row;
      by.set(member.stack_id, [...(by.get(member.stack_id) ?? []), member]);
    }
    return by;
  };
  const [withAuto, firstMembers] = await Promise.all([
    supabase.from("book_stacks").select("id, name, auto_name").eq("user_id", userId),
    members().catch(() => new Map<string, Member[]>()),
  ]);
  let stacks = withAuto.data as StackRow[] | null;
  if (withAuto.error) {
    // Before the auto_name column exists: stored names only.
    const plain = await supabase.from("book_stacks").select("id, name").eq("user_id", userId);
    if (plain.error) return {};
    stacks = plain.data as StackRow[];
  }
  stacks ??= [];
  const names: Record<string, string> = Object.fromEntries(stacks.map((r) => [r.id, r.name]));
  const autos = new Set(stacks.filter((s) => s.auto_name).map((s) => s.id));
  if (!autos.size) return names;
  try {
    const ofAutos = (all: Map<string, Member[]>) => new Map([...all].filter(([id]) => autos.has(id)));
    let by = ofAutos(firstMembers);
    const unknown = [...by.values()].filter((rows) => rows.length > 1 && !sharedSeries(rows)).flat();
    if (unknown.length && (await fillBookSeries(unknown.map((r) => r.book_id))) > 0) by = ofAutos(await members());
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

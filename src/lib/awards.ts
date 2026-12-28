import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import {
  AWARDS,
  decadeOf,
  decadesOf,
  noWinner,
  winnersRead,
  type Award,
  type AwardCategory,
  type AwardEntry,
  type AwardGroup,
} from "@/domain/awards";
import { keysFor, type ShelfStatus, type Suggestion, type SuggestionRow } from "@/domain/discovery";
import { awardList, categoriesOf } from "@/lib/award-lists";
import { fromAwards, readerContext, wearRowCovers, type ShelfRow } from "@/lib/discovery";

/** Every key of the books somebody finished: what "You've read 12 of 98 winners" counts. */
function readKeys(shelf: ShelfRow[]): Set<string> {
  return new Set(shelf.filter((e) => e.status === "finished").flatMap((e) => keysFor(e.book.open_library_id, e.book.title, e.book.authors)));
}

/** An award's books, those the reader has shown as their own copy with where they've got to. */
async function awardItems(books: { entry: AwardEntry; reason: string }[], ctx: Awaited<ReturnType<typeof readerContext>>): Promise<Suggestion[]> {
  const mine = new Map<string, ShelfRow>();
  for (const e of ctx.shelf) for (const k of keysFor(e.book.open_library_id, e.book.title, e.book.authors)) mine.set(k, e);
  return (await fromAwards(books, ctx.lang)).map((s) => {
    const own = keysFor(s.candidate.openLibraryId, s.candidate.title, s.candidate.authors)
      .map((k) => mine.get(k))
      .find(Boolean);
    if (!own) return ctx.annotate({ ...s, whole: true });
    const shelf = own.status as ShelfStatus;
    const coverUrl = own.book.cover_url ?? s.candidate.coverUrl;
    return ctx.annotate({ ...s, whole: true, bookId: own.book.id, shelf, onShelf: shelf === "want_to_read", candidate: { ...s.candidate, coverUrl } });
  });
}

export interface AwardSummary {
  slug: string;
  name: string;
  about: string;
  group: AwardGroup;
  /** The newest winner of its first category. */
  latest: { year: number; item: Suggestion } | null;
  /** How many of its winners the reader has read, all categories together. */
  read: number;
  total: number;
}

/** Every award, for the page that lists them. */
export async function loadAwards(supabase: SupabaseClient, userId: string): Promise<AwardSummary[]> {
  const ctx = await readerContext(supabase, userId);
  const read = readKeys(ctx.shelf);
  const awards = AWARDS.map((award) => ({ award, categories: categoriesOf(award) })).filter((a) => a.categories.length > 0);
  const newest = awards.map(({ award, categories }) => {
    const year = awardList(award.slug, categories[0].slug).find((y) => !noWinner(y));
    return year ? { year: year.year, entry: year.entries[0] } : null;
  });
  const items = await awardItems(newest.map((n) => ({ entry: n?.entry ?? { title: "", authors: [], won: true, workId: null }, reason: "" })), ctx);
  await wearRowCovers(supabase, [{ id: "award", title: "", note: null, items }], ctx.lang);
  return awards.map(({ award, categories }, i) => {
    const counts = categories.map((c) => winnersRead(awardList(award.slug, c.slug), read));
    const latest = newest[i];
    return {
      slug: award.slug,
      name: award.name,
      about: award.about,
      group: award.group,
      latest: latest && { year: latest.year, item: items[i] },
      read: counts.reduce((n, c) => n + c.read, 0),
      total: counts.reduce((n, c) => n + c.total, 0),
    };
  });
}

export const AWARD_VIEWS = ["years", "winners"] as const;
export type AwardView = (typeof AWARD_VIEWS)[number];

export interface AwardChoice {
  category: AwardCategory;
  view: AwardView;
  decade: number;
}

/** What to show, from an address: anything missing or made up becomes the first choice. */
export function awardChoice(award: Award, asked: { category?: string | null; view?: string | null; decade?: string | null }): AwardChoice | null {
  const categories = categoriesOf(award);
  const category = categories.find((c) => c.slug === asked.category) ?? categories[0];
  if (!category) return null;
  const decades = decadesOf(awardList(award.slug, category.slug));
  return {
    category,
    view: asked.view === "winners" ? "winners" : "years",
    decade: decades.find((d) => String(d) === asked.decade) ?? decades[0],
  };
}

export interface AwardPage {
  categories: { slug: string; name: string }[];
  decades: number[];
  read: number;
  total: number;
  /** A row for each year, or in the winners view one for each decade. */
  rows: SuggestionRow[];
}

/** One award: a decade of winners and nominees year by year, or every winner. */
export async function loadAward(supabase: SupabaseClient, userId: string, award: Award, { category, view, decade }: AwardChoice): Promise<AwardPage> {
  const ctx = await readerContext(supabase, userId);
  const years = awardList(award.slug, category.slug);
  const decades = decadesOf(years);
  const lists =
    view === "winners"
      ? decades.map((d) => ({
          title: `${d}s`,
          note: null,
          books: years.filter((y) => decadeOf(y.year) === d).flatMap((y) => y.entries.filter((e) => e.won).map((entry) => ({ entry, reason: String(y.year) }))),
        }))
      : years
          .filter((y) => decadeOf(y.year) === decade)
          .map((y) => ({
            title: String(y.year),
            note: noWinner(y) ? "No prize was given this year" : null,
            books: y.entries.map((entry) => ({ entry, reason: entry.won ? "Winner" : award.runnerUp.label })),
          }));
  const items = await awardItems(lists.flatMap((l) => l.books), ctx);
  let at = 0;
  const rows = lists
    .map(({ title, note, books }): SuggestionRow => ({ id: "award", title, note, items: items.slice(at, (at += books.length)) }))
    .filter((r) => r.items.length > 0);
  await wearRowCovers(supabase, rows, ctx.lang);
  return { categories: categoriesOf(award).map(({ slug, name }) => ({ slug, name })), decades, ...winnersRead(years, readKeys(ctx.shelf)), rows };
}

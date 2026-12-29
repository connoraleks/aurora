import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { AUTHOR_WORK_FIELDS, parseAuthorWorks, type AuthorBook } from "@/domain/author-catalog";
import { authorKey } from "@/domain/author-search";
import { isoLanguage } from "@/domain/covers";
import { isOddEdition, seriesKey, seriesLike } from "@/domain/discovery";
import { bookKey, matchScore, searchWords } from "@/domain/search";
import { SERIES_COVERS, booksKnown, gatherSeries, joinSeries, rankSeries, type SeriesResult } from "@/domain/series-search";
import { withWhatWeKnow, worksByAuthor } from "@/lib/authors";
import { hardcoverSeriesSearch } from "@/lib/hardcover-search";
import { openLibraryJson } from "@/lib/open-library";
import { wearLibraryCovers } from "@/lib/suggested-covers";

/** Series search needs three letters, like authors: shorter words match half the catalog. */
export const MIN_SERIES_QUERY = 3;

async function quietly<T>(work: Promise<T[]>, what: string): Promise<T[]> {
  try {
    return await work;
  } catch (error) {
    console.warn(`${what} failed`, error instanceof Error ? error.message : error);
    return [];
  }
}

const listUrl = (q: string, limit: number, lang: string) =>
  `https://openlibrary.org/search.json?${new URLSearchParams({ q, fields: AUTHOR_WORK_FIELDS, sort: "readinglog", limit: String(limit), lang: isoLanguage(lang) })}`;

interface CatalogRow {
  title: string;
  authors: string[];
  cover_url: string | null;
  published_year: number | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
  subjects: string[] | null;
  series_name: string;
  series_position: number | string | null;
  series_count: number | null;
  comic_kind: string | null;
}

type OurBook = AuthorBook & { seriesCount: number | null };

/** Books in our own catalog whose series' name has all of these in it. Comics have their own search. */
async function ourSeriesBooks(supabase: SupabaseClient, parts: readonly string[]): Promise<OurBook[]> {
  let asked = supabase
    .from("books")
    .select("title, authors, cover_url, published_year, page_count, isbn13, open_library_id, subjects, series_name, series_position, series_count, comic_kind")
    .is("comic_kind", null)
    .is("merged_into", null);
  for (const part of parts) asked = asked.ilike("series_name", part);
  const { data, error } = await asked.order("series_position", { ascending: true }).limit(200);
  if (error) throw error;
  return ((data ?? []) as unknown as CatalogRow[])
    .filter((b) => !isOddEdition(b.title, null, b.subjects ?? []))
    .map((b) => ({
      title: b.title,
      subtitle: null,
      authors: b.authors,
      coverUrl: b.cover_url,
      publishedYear: b.published_year,
      pageCount: b.page_count,
      isbn13: b.isbn13,
      openLibraryId: b.open_library_id,
      googleBooksId: null,
      seriesName: b.series_name,
      seriesPosition: b.series_position == null ? null : Number(b.series_position),
      seriesCount: b.series_count,
    }));
}

/**
 * Series that fit what was typed, best first: from the books Open Library files under them, our
 * own catalog, and Hardcover's series search. No one of them knows them all (Open Library has no
 * "Murderbot Diaries"), and one that isn't answering is done without. Each comes with its first
 * covers, as they'd look in a library.
 */
export async function searchSeries(supabase: SupabaseClient, query: string, lang: string, limit = 8): Promise<SeriesResult[]> {
  const words = searchWords(query.slice(0, 100));
  if (words.join("").length < MIN_SERIES_QUERY) return [];
  const last = words[words.length - 1];
  // Whole words but for the last, which is still being typed.
  const typed = [...words.slice(0, -1), last.length >= 3 ? `${last}*` : last].join(" ");
  const fits = (name: string) => matchScore(query, name) > 0;
  const [listed, ours, hardcover] = await Promise.all([
    quietly(
      openLibraryJson(listUrl(`series_name:(${typed})`, 60, lang), { timeoutMs: 4000 }).then((json) => parseAuthorWorks(json, lang, fits)),
      "Series search",
    ),
    quietly(
      ourSeriesBooks(
        supabase,
        words.map((w) => `%${w}%`),
      ),
      "Series search of our catalog",
    ),
    hardcoverSeriesSearch(query),
  ]);
  const counts = new Map<string, number>();
  for (const b of ours) counts.set(seriesKey(b.seriesName ?? ""), Math.max(counts.get(seriesKey(b.seriesName ?? "")) ?? 0, b.seriesCount ?? 0));
  // One list first, so a book both have is one book.
  const found = gatherSeries([...listed, ...ours].filter((b) => b.seriesName && fits(b.seriesName)));
  const known = found.map((s) => ({
    key: s.key,
    name: s.name,
    author: s.author,
    // How many are out, when we've counted (Hardcover also lists the ones to come).
    count: counts.get(s.key) || booksKnown(s.books),
    books: s.books.slice(0, SERIES_COVERS),
  }));
  const extra = hardcover.filter((h) => !known.some((k) => k.key === h.key && k.count > 1 && (!h.author || !k.author || authorKey(h.author) === authorKey(k.author))));
  const best = rankSeries(query, joinSeries(known, extra), limit);
  // In place: the cover each one has, or would have, in a library.
  await wearLibraryCovers(
    supabase,
    best.flatMap((s) => s.books).filter((b): b is AuthorBook => "openLibraryId" in b),
    lang,
  );
  return best.map((s) => ({ ...s, books: s.books.map(({ title, authors, coverUrl }) => ({ title, authors, coverUrl })) }));
}

export interface SeriesBooks {
  name: string;
  author: string | null;
  /** In reading order. */
  books: AuthorBook[];
}

/** One lookup of what Book Worms knows takes this many books. */
const MOST_BOOKS = 100;

/**
 * The books of one series, by its name and (for a name two authors use) its author: what Open
 * Library and our catalog file under it, and the author's other books that turn out to be in it
 * (our catalog and Hardcover say so). Each is tagged like a book search result, wearing its
 * library cover. Throws only when nobody answered.
 */
export async function booksInSeries(supabase: SupabaseClient, userId: string, name: string, author: string | null, lang: string): Promise<SeriesBooks> {
  const key = seriesKey(name);
  const isIt = (other: string | null | undefined) => !!other && seriesKey(other) === key;
  let unanswered: unknown = null;
  const listed = openLibraryJson(listUrl(`series_name:"${name.replace(/["\\]/g, "")}"`, 100, lang))
    .then((json) => parseAuthorWorks(json, lang, isIt))
    .catch((error) => {
      unanswered = error;
      return [] as AuthorBook[];
    });
  const [found, ours] = await Promise.all([listed, quietly(ourSeriesBooks(supabase, [seriesLike(name)]), "Series books in our catalog")]);
  const stated = [...found, ...ours].filter((b) => isIt(b.seriesName));
  const groups = gatherSeries(stated);
  const theirs = (names: readonly (string | null)[]) => !!author && names.some((n) => n && authorKey(n) === authorKey(author));
  // Theirs, or one they had a hand in; a name only one series has is that one.
  const group =
    groups.find((g) => theirs([g.author])) ?? groups.find((g) => theirs(g.books.flatMap((b) => b.authors))) ?? (!author || groups.length === 1 ? groups[0] : undefined);
  const by = author ?? group?.author ?? null;

  // Books that belong but don't say so: only their author's own list can turn those up.
  const more = by ? await quietly(worksByAuthor(by, null, { limit: 80, lang }), "Series books by author") : [];
  const seen = new Set<string>();
  const all = [...(group?.books ?? []), ...more].filter((b) => {
    const id = bookKey(b.title);
    return seen.has(id) ? false : !!seen.add(id);
  });
  if (!all.length && unanswered) throw unanswered;
  const place = new Map((group?.books ?? []).map((b) => [bookKey(b.title), b.seriesPosition ?? null]));
  const known = await withWhatWeKnow(supabase, userId, by ?? "", all.slice(0, MOST_BOOKS), lang);
  const books = known.flatMap((b, i) => {
    const said = place.get(bookKey(all[i].title));
    if (said === undefined) return isIt(b.seriesName) ? [b] : [];
    // A book can be in two series: here it has its number in this one.
    return [{ ...b, seriesName: name, seriesPosition: isIt(b.seriesName) ? (b.seriesPosition ?? said) : said }];
  });
  const whole = gatherSeries(books.map((b) => ({ ...b, seriesName: name })))[0];
  return { name: group?.name ?? name, author: by, books: whole?.books ?? [] };
}

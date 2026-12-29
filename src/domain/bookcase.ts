/**
 * Arranging a reader's shelf for display: sections by status, finished books grouped by the
 * year they were finished, sorting, and custom shelves. Pure TypeScript, shared by the
 * reader's own Shelf page and their profile (what friends see). The iPhone app mirrors this
 * in ios/Aurora/Shelf/Bookcase.swift.
 */

import { seriesOf, seriesShelves, type MissingBook, type TitleSeries } from "./series-shelf";

export type BookcaseStatus = "reading" | "want_to_read" | "finished" | "did_not_finish";

export interface BookcaseEntry {
  id: string;
  status: BookcaseStatus;
  rating: number | null;
  finished_on: string | null;
  updated_at: string;
  progress_percent?: number | null;
  /** The reader's own place for it within its Library section (0 = not placed: newest first). */
  library_position?: number | null;
  /** The reader's own place for it on the one Read shelf of "Group by Status" (0 = not placed). */
  read_position?: number | null;
  /** The stack it's grouped into in the reader's Library, if any. */
  stack_id?: string | null;
  /** The reader's own place for it inside its stack (0 = not placed: see stackOrder). */
  stack_position?: number | null;
  /** The reader's own series fix for this copy ('' = not in a series). */
  series_name?: string | null;
  series_position?: number | string | null;
  /** The series it's named after (series-shelf.ts withTitleSeries), when the catalog doesn't say. */
  title_series?: TitleSeries | null;
  /** The reader's own genre for this copy (a slug from genres.ts), when they set one. */
  genre?: string | null;
  book: {
    title: string;
    authors: string[];
    subtitle?: string | null;
    series_name?: string | null;
    series_position?: number | string | null;
    series_count?: number | null;
    /** Set on comics (single issues, collected editions, graphic novels, manga). */
    comic_kind?: string | null;
    /** Genre slugs from the catalog, most fitting first (books.subjects). */
    subjects?: readonly string[] | null;
  };
}

export const SORTS = ["recent", "title", "author", "series", "rating", "finished", "custom"] as const;
export type BookcaseSort = (typeof SORTS)[number];
/** Sorts for someone else's bookcase; "custom" (your own arrangement) is for your Library and shelves. */
export const GENERAL_SORTS = SORTS.filter((s) => s !== "custom");

export const SORT_LABELS: Record<BookcaseSort, string> = {
  recent: "Recently updated",
  title: "Title",
  author: "Author",
  series: "Series",
  rating: "Rating",
  finished: "Date finished",
  custom: "My order",
};

/** A sort in a sentence: over a bookcase that isn't in your own order, and when a dropped book goes back. */
export const SORT_NOTES: Record<Exclude<BookcaseSort, "custom">, string> = {
  recent: "Recently updated first",
  title: "Sorted by title",
  author: "Sorted by author",
  series: "Sorted by series",
  rating: "Sorted by rating",
  finished: "Sorted by date finished",
};

/** What switches a bookcase to your own order. */
export const USE_MY_ORDER = "Use My order";

/**
 * Your own Library and custom shelves open in your own order (drag to arrange); someone
 * else's bookcase in recently updated. `arrangeable` = your Library, or a custom shelf.
 */
export function defaultSort(arrangeable: boolean): BookcaseSort {
  return arrangeable ? "custom" : "recent";
}

export function parseSort(value: unknown, arrangeable = false): BookcaseSort {
  if (value === "custom" && !arrangeable) return "recent";
  return SORTS.includes(value as BookcaseSort) ? (value as BookcaseSort) : defaultSort(arrangeable);
}

/** Your own order within a Library section: placed books by place, the rest keep `list`'s order (stable). */
export function byLibraryOrder<T extends { library_position?: number | null }>(list: readonly T[]): T[] {
  return [...list].sort((a, b) => (a.library_position ?? 0) - (b.library_position ?? 0));
}

/**
 * Your own order of the one Read shelf ("Group by Status"): the books you haven't placed
 * keep `list`'s order (most recently finished first) ahead of the ones you have, so the shelf
 * reads by date read until you move a book and a book you just finished lands on top.
 */
export function byReadOrder<T extends { read_position?: number | null }>(list: readonly T[]): T[] {
  return [...list].sort((a, b) => (a.read_position ?? 0) - (b.read_position ?? 0));
}

/**
 * Home's order for your Reading books: the one you were last in first (read in the app,
 * logged progress on, or started; see last_active_at), then by last update. The first is
 * Home's main book, its backdrop and the widgets' book. Mirrored by Bookcase.byRecentActivity
 * in ios/Aurora/Shelf/Bookcase.swift.
 */
export function byRecentActivity<T extends { last_active_at?: string | null; updated_at: string }>(list: readonly T[]): T[] {
  const at = (s: string | null | undefined) => (s ? Date.parse(s) : Number.NEGATIVE_INFINITY);
  return [...list].sort((a, b) => at(b.last_active_at) - at(a.last_active_at) || at(b.updated_at) - at(a.updated_at));
}

/** "Le Guin" from "Ursula K. Le Guin" is too clever; sort by the last word of the first author. */
function authorKey(e: BookcaseEntry): string {
  const name = e.book.authors[0]?.trim() ?? "";
  const last = name.split(/\s+/).pop() ?? "";
  return `${last} ${name}`.toLowerCase();
}

/** A title as lists are ordered by it: "The Hobbit" stands under H. */
export const titleOrderKey = (title: string): string => title.replace(/^(the|a|an)\s+/i, "").toLowerCase();

function titleKey(e: BookcaseEntry): string {
  return titleOrderKey(e.book.title);
}

export function sortEntries<T extends BookcaseEntry>(entries: readonly T[], sort: BookcaseSort): T[] {
  const list = [...entries];
  const byTitle = (a: T, b: T) => titleKey(a).localeCompare(titleKey(b));
  switch (sort) {
    case "title":
      return list.sort(byTitle);
    case "author":
      return list.sort((a, b) => authorKey(a).localeCompare(authorKey(b)) || byTitle(a, b));
    case "series": {
      // By series, in reading order; books outside a series last, by title.
      const key = (e: T) => {
        const p = seriesOf(e);
        return p ? `0 ${p.key} ${String(Math.round((p.position ?? 9999) * 100)).padStart(7, "0")}` : "1";
      };
      return list.sort((a, b) => key(a).localeCompare(key(b)) || byTitle(a, b));
    }
    case "rating":
      // Rated books first, best first; unrated after, by title.
      return list.sort((a, b) => (b.rating ?? -1) - (a.rating ?? -1) || byTitle(a, b));
    case "finished":
      // Most recently finished first; books without a date go last.
      return list.sort(
        (a, b) => (b.finished_on ?? "").localeCompare(a.finished_on ?? "") || b.updated_at.localeCompare(a.updated_at),
      );
    case "custom":
      // A custom shelf arrives in the reader's own order; keep it.
      return list;
    default:
      return list.sort((a, b) => b.updated_at.localeCompare(a.updated_at));
  }
}

export interface YearGroup<T> {
  /** null for books read so long ago the reader doesn't remember when. */
  year: number | null;
  entries: T[];
}

/** Finished books by the year they were finished, newest year first, undated last. */
export function finishedByYear<T extends BookcaseEntry>(entries: readonly T[], sort: BookcaseSort = "finished"): YearGroup<T>[] {
  const groups = new Map<number | null, T[]>();
  for (const e of entries) {
    if (e.status !== "finished") continue;
    const year = e.finished_on ? Number(e.finished_on.slice(0, 4)) : null;
    groups.set(year, [...(groups.get(year) ?? []), e]);
  }
  return [...groups.entries()]
    .sort(([a], [b]) => (a == null ? 1 : b == null ? -1 : b - a))
    .map(([year, list]) => ({ year, entries: sortEntries(list, sort) }));
}

export const STATUS_TITLES: Record<BookcaseStatus, string> = {
  reading: "Reading now",
  want_to_read: "Want to read",
  finished: "Read",
  did_not_finish: "Didn't finish",
};

export function countLabel(n: number, kind: BookcaseKind | null = null): string {
  if (kind === "comics") return `${n} ${n === 1 ? "comic" : "comics"}`;
  return `${n} ${n === 1 ? "book" : "books"}`;
}

/**
 * Books or comics: a bookcase can show only one. Comics are anything marked as a comic
 * (single issues, collected editions, graphic novels, manga); books are everything else.
 * Mirrors BookcaseKind in ios/Aurora/Shelf/Bookcase.swift.
 */
export const KINDS = ["books", "comics"] as const;
export type BookcaseKind = (typeof KINDS)[number];

export const KIND_LABELS: Record<BookcaseKind, string> = { books: "Books", comics: "Comics" };

export function parseKind(value: unknown): BookcaseKind | null {
  return KINDS.includes(value as BookcaseKind) ? (value as BookcaseKind) : null;
}

export function isComic(e: Pick<BookcaseEntry, "book">): boolean {
  return e.book.comic_kind != null;
}

/** Only the books, or only the comics (null = everything). */
export function filterKind<T extends Pick<BookcaseEntry, "book">>(entries: readonly T[], kind: BookcaseKind | null): T[] {
  if (!kind) return [...entries];
  return entries.filter((e) => isComic(e) === (kind === "comics"));
}

/** Whether the Books / Comics switch is worth showing: the bookcase holds both (or one is picked). */
export function offersKindFilter(entries: readonly Pick<BookcaseEntry, "book">[], kind: BookcaseKind | null): boolean {
  if (kind) return true;
  const comics = entries.filter(isComic).length;
  return comics > 0 && comics < entries.length;
}

/** Trimmed shelf name, or an error message. Mirrors the collections migration's checks. */
export function validateShelfName(name: string, existing: readonly string[]): { name: string } | { error: string } {
  const trimmed = name.trim().replace(/\s+/g, " ");
  if (!trimmed) return { error: "Give the shelf a name." };
  if (trimmed.length > 60) return { error: "Keep shelf names under 60 characters." };
  if (existing.some((n) => n.trim().toLowerCase() === trimmed.toLowerCase())) return { error: "You already have a shelf with that name." };
  return { name: trimmed };
}

export const STATUS_FILTERS = ["reading", "want_to_read", "finished", "did_not_finish"] as const;

export function parseStatus(value: unknown): BookcaseStatus | null {
  return STATUS_FILTERS.includes(value as BookcaseStatus) ? (value as BookcaseStatus) : null;
}

/** Lower case, accents and punctuation dropped, so "bronte" finds "Brontë". */
function searchKey(text: string): string {
  return text
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
}

/**
 * Search inside a reader's own library: every word typed has to appear in the title,
 * subtitle, an author or the series. Optionally only one status, and only books or comics. The iPhone app mirrors
 * this in Bookcase.filter.
 */
export function filterEntries<T extends BookcaseEntry>(
  entries: readonly T[],
  opts: { query?: string | null; status?: BookcaseStatus | null; kind?: BookcaseKind | null },
): T[] {
  const words = searchKey(opts.query ?? "").split(" ").filter(Boolean);
  return entries.filter((e) => {
    if (opts.status && e.status !== opts.status) return false;
    if (opts.kind && isComic(e) !== (opts.kind === "comics")) return false;
    if (words.length === 0) return true;
    const hay = searchKey(
      [e.book.title, e.book.subtitle, ...e.book.authors, e.series_name || e.book.series_name].filter(Boolean).join(" "),
    );
    return words.every((w) => hay.includes(w));
  });
}

/** Covers in a grid, a list, or spines on shelves (src/domain/spines.ts) with Reading now face-out. */
export const VIEWS = ["covers", "list", "spines"] as const;
export type BookcaseView = (typeof VIEWS)[number];

export function parseView(value: unknown): BookcaseView {
  return value === "list" || value === "spines" ? value : "covers";
}

/** In the Spines view, the books being read stand face-out; every other section shows spines. */
export const FACE_OUT_SECTION = "reading";

export interface BookcaseSection<T> {
  key: string;
  title: string;
  entries: T[];
  /** Set on series shelves when sorting by series. */
  series?: { key: string; summary: string; missing: MissingBook[] };
  /** Shown in place of the book count ("4 series"). */
  count?: string;
}

/**
 * The whole shelf as display sections: reading now, then what they've read (by year when
 * sorting by date), then want to read, then didn't finish. Empty sections are left out.
 */
export function bookcaseSections<T extends BookcaseEntry>(
  entries: readonly T[],
  requested: BookcaseSort,
  missing: Record<string, MissingBook[]> = {},
): BookcaseSection<T>[] {
  // My order on a whole bookcase: each section in your own order, unplaced books by
  // recently updated (finished years by date), so it reads as Recently updated until you arrange.
  const sort: BookcaseSort = requested === "custom" ? "recent" : requested;
  const own = (list: T[]) => (requested === "custom" ? byLibraryOrder(list) : list);
  if (sort === "series") {
    // One shelf per series in reading order, then everything else, so no book is hidden.
    const { series, standalone } = seriesShelves(entries, missing);
    const sections: BookcaseSection<T>[] = series.map((s) => ({
      key: `series-${s.key}`,
      title: s.name,
      entries: s.entries,
      series: { key: s.key, summary: s.summary, missing: s.missing },
    }));
    if (standalone.length > 0) {
      sections.push({ key: "standalone", title: series.length > 0 ? "Not in a series" : "No series found yet", entries: standalone });
    }
    return sections;
  }
  const of = (status: BookcaseStatus) => sortEntries(entries.filter((e) => e.status === status), sort);
  const sections: BookcaseSection<T>[] = [{ key: "reading", title: STATUS_TITLES.reading, entries: own(of("reading")) }];
  if (sort === "recent" || sort === "finished") {
    for (const group of finishedByYear(entries, "finished")) {
      sections.push({
        key: `finished-${group.year ?? "undated"}`,
        title: group.year == null ? "Read, date unknown" : `Read in ${group.year}`,
        entries: own(group.entries),
      });
    }
  } else {
    sections.push({ key: "finished", title: STATUS_TITLES.finished, entries: of("finished") });
  }
  sections.push({ key: "want_to_read", title: STATUS_TITLES.want_to_read, entries: own(of("want_to_read")) });
  sections.push({ key: "did_not_finish", title: STATUS_TITLES.did_not_finish, entries: own(of("did_not_finish")) });
  return sections.filter((s) => s.entries.length > 0);
}

/**
 * Library sections you've folded shut on this device (web: a cookie, so the page arrives
 * folded; iPhone: an app setting), by section key ("reading", "finished-2024", "series-…").
 * Kept to the most recent few dozen so the cookie stays small.
 */
export const COLLAPSED_COOKIE = "library_collapsed";
export const MAX_COLLAPSED = 60;

/** The folded section keys stored in the cookie; anything unreadable counts as none. */
export function parseCollapsed(raw: string | null | undefined): string[] {
  if (!raw) return [];
  try {
    const list: unknown = JSON.parse(decodeURIComponent(raw));
    if (!Array.isArray(list)) return [];
    return [...new Set(list.filter((k): k is string => typeof k === "string" && k.length > 0 && k.length <= 200))].slice(-MAX_COLLAPSED);
  } catch {
    return [];
  }
}

/** The cookie value for a list of folded section keys. */
export function serializeCollapsed(keys: readonly string[]): string {
  return encodeURIComponent(JSON.stringify(keys.slice(-MAX_COLLAPSED)));
}

/** Fold or unfold one section: the new list (most recently folded last). */
export function toggleCollapsed(keys: readonly string[], key: string, collapsed: boolean): string[] {
  const rest = keys.filter((k) => k !== key);
  return (collapsed ? [...rest, key] : rest).slice(-MAX_COLLAPSED);
}

/**
 * Profile bookcases keep their own folds, apart from your Library's, in one cookie for every
 * profile: each key is the owner's short id and a section key ("3f2a9c1b:finished-2024"), so
 * folding Want to read on one friend's profile leaves it open on the others and in your
 * Library. The short id (8 hex digits of the user id) keeps the cookie small.
 */
export const PROFILE_COLLAPSED_COOKIE = "profile_collapsed";

/** What a profile's stored fold keys start with. */
export function profileFoldPrefix(ownerId: string): string {
  return `${ownerId.replace(/-/g, "").slice(0, 8).toLowerCase()}:`;
}

/** The section keys folded shut on one person's profile, from the profile cookie's keys. */
export function profileFolds(keys: readonly string[], ownerId: string): string[] {
  const prefix = profileFoldPrefix(ownerId);
  return keys.filter((k) => k.startsWith(prefix) && k.length > prefix.length).map((k) => k.slice(prefix.length));
}

/**
 * Whether the Library's sections can be folded: the whole Library, not one shelf or stack,
 * and not a search or status filter (matches inside a folded section would be hidden).
 */
export function sectionsFold(opts: { shelf: boolean; stack: boolean; searching: boolean }): boolean {
  return !opts.shelf && !opts.stack && !opts.searching;
}

/** Link to a bookcase with the given options, leaving defaults out of the URL. */
export function bookcaseHref(
  base: string,
  opts: {
    view?: BookcaseView;
    sort?: BookcaseSort;
    shelf?: string | null;
    query?: string | null;
    status?: BookcaseStatus | null;
    /** Only books or only comics. */
    kind?: BookcaseKind | null;
    /** Only the books carrying one of your own tags (your Library). */
    tag?: string | null;
    /** Your own Library (custom order applies), not a friend's. */
    own?: boolean;
  },
): string {
  const q = new URLSearchParams();
  if (opts.query?.trim()) q.set("q", opts.query.trim());
  if (opts.status) q.set("status", opts.status);
  if (opts.tag) q.set("tag", opts.tag);
  if (opts.kind) q.set("type", opts.kind);
  if (opts.shelf) q.set("shelf", opts.shelf);
  const arrangeable = !!opts.shelf || !!opts.own;
  const sort = opts.sort === "custom" && !arrangeable ? "recent" : opts.sort;
  if (sort && sort !== defaultSort(arrangeable)) q.set("sort", sort);
  if (opts.view && opts.view !== "covers") q.set("view", opts.view);
  const s = q.toString();
  return s ? `${base}?${s}` : base;
}

/** What dropping a book on a section of the bookcase does (drag and drop in your Library). */
export type SectionDrop =
  | { kind: "status"; status: Exclude<BookcaseStatus, "finished"> }
  /** Read, on no remembered date. */
  | { kind: "undated" }
  /** Read: ask for the day, starting from `suggested` (YYYY-MM-DD). */
  | { kind: "pick_date"; suggested: string };

/** Sections that take a dropped book: the status ones, not series shelves. */
export function sectionTakesDrops(key: string): boolean {
  return key === "finished" || key.startsWith("finished-") || ["reading", "want_to_read", "did_not_finish"].includes(key);
}

/**
 * Dropping a book on a section: move it to that status, or to Read in that year (asking for
 * the day) or Read with no date. Null when it's already there. `today` is the reader's
 * YYYY-MM-DD. A book moved to another year keeps its month and day where it can.
 */
export function sectionDrop(
  key: string,
  entry: Pick<BookcaseEntry, "status" | "finished_on">,
  today: string,
): SectionDrop | null {
  if (key === "reading" || key === "want_to_read" || key === "did_not_finish") {
    return entry.status === key ? null : { kind: "status", status: key };
  }
  if (key === "finished-undated") {
    return entry.status === "finished" && entry.finished_on == null ? null : { kind: "undated" };
  }
  if (key === "finished") {
    return entry.status === "finished" ? null : { kind: "pick_date", suggested: entry.finished_on ?? today };
  }
  const year = /^finished-(\d{4})$/.exec(key)?.[1];
  if (!year) return null;
  if (entry.status === "finished" && entry.finished_on?.startsWith(year)) return null;
  return { kind: "pick_date", suggested: dayInYear(year, entry.finished_on, today) };
}

function dayInYear(year: string, from: string | null, today: string): string {
  if (today.startsWith(year)) return from && `${year}${from.slice(4)}` <= today ? `${year}${from.slice(4)}` : today;
  const monthDay = from?.slice(4) ?? "-12-31";
  // Feb 29 doesn't exist in most years.
  return monthDay === "-02-29" && Number(year) % 4 !== 0 ? `${year}-02-28` : `${year}${monthDay}`;
}

/**
 * One tile of a Library section: a book, or a stack of books grouped like an iPhone folder.
 * `series` is set on an automatic series stack (Stack series): the series' key; `id` is then
 * seriesStackId(key), not a book_stacks id.
 */
export type SectionItem<T> = { kind: "book"; entry: T } | { kind: "stack"; id: string; name: string; entries: T[]; series?: string };

/** Books of this section that sit in a stack shown in another section ("3 more in your “Dune” stack"). */
export interface StackElsewhere {
  id: string;
  name: string;
  /** How many of this section's books are in it. */
  count: number;
  /** Key of the section the stack is shown in. */
  home: string;
  /** The series' key, on an automatic series stack. */
  series?: string;
}

export interface SectionLayout<T> {
  items: SectionItem<T>[];
  elsewhere: StackElsewhere[];
}

/** The id an automatic series stack goes by in a layout. */
export function seriesStackId(key: string): string {
  return `series:${key}`;
}

/**
 * Your Library's sections with stacks folded in. A stack of two or more books shows as one
 * tile holding all of them, in the first section (top to bottom) that has one of its books:
 * with Read split by year that is the year of the latest finish, so a series read over
 * several years stays together. The tile stands where the first of that section's own
 * stacked books would be. In the other sections its books are left out of the tiles and
 * listed under `elsewhere`, so every book still counts in the year it was read. A stack
 * with one book showing (the rest filtered out) shows that book on its own.
 *
 * Your own stacks (stack_id) show on the status sections (see sectionTakesDrops). With
 * `stackSeries`, every series with two or more books on a shelf is stacked too, on any shelf
 * except Reading now and the one-series shelves; a stack of your own that is exactly a series
 * gives way to it, so books you add to the series later join by themselves. Stacks reach
 * across the Read-by-year sections only; any other shelf stacks its own books.
 * Keyed by section key. Mirrored by Bookcase.libraryLayout in ios/Aurora/Shelf/Bookcase.swift.
 */
export function libraryLayout<T extends BookcaseEntry & { id: string }>(
  sections: readonly { key: string; entries: readonly T[] }[],
  stackNames: Readonly<Record<string, string>>,
  opts: { stackSeries?: boolean } = {},
): Record<string, SectionLayout<T>> {
  // Your own stacks that are exactly one series: Stack series takes those over.
  const superseded = new Set<string>();
  if (opts.stackSeries) {
    const own = new Map<string, T[]>();
    for (const e of new Set(sections.flatMap((s) => s.entries))) {
      if (e.stack_id && stackNames[e.stack_id] != null) own.set(e.stack_id, [...(own.get(e.stack_id) ?? []), e]);
    }
    for (const [id, list] of own) if (sharedSeries(list) != null) superseded.add(id);
  }
  /** The stack a book belongs to on a section, if any. */
  const stackOf = (e: T, sectionKey: string): { id: string; name: string; series?: string } | null => {
    if (e.stack_id && stackNames[e.stack_id] != null && !superseded.has(e.stack_id) && sectionTakesDrops(sectionKey)) {
      return { id: e.stack_id, name: stackNames[e.stack_id] };
    }
    if (!opts.stackSeries || sectionKey === "reading" || sectionKey.startsWith("series-")) return null;
    const placement = seriesOf(e);
    return placement ? { id: seriesStackId(placement.key), name: placement.name, series: placement.key } : null;
  };
  // Stacks reach across the Read-by-year sections; every other section keeps to itself.
  const scopeOf = (sectionKey: string) => (sectionKey.startsWith("finished") ? "finished" : sectionKey);
  const slot = (sectionKey: string, id: string) => `${scopeOf(sectionKey)}\n${id}`;

  const members = new Map<string, T[]>();
  const home = new Map<string, string>();
  for (const section of sections) {
    for (const e of section.entries) {
      const stack = stackOf(e, section.key);
      if (!stack) continue;
      const at = slot(section.key, stack.id);
      members.set(at, [...(members.get(at) ?? []), e]);
      if (!home.has(at)) home.set(at, section.key);
    }
  }
  const layout: Record<string, SectionLayout<T>> = {};
  for (const section of sections) {
    const items: SectionItem<T>[] = [];
    const elsewhere = new Map<string, StackElsewhere>();
    const placed = new Set<string>();
    for (const e of section.entries) {
      const stack = stackOf(e, section.key);
      const at = stack ? slot(section.key, stack.id) : "";
      const books = stack ? members.get(at) : undefined;
      if (!stack || !books || books.length < 2) {
        items.push({ kind: "book", entry: e });
        continue;
      }
      // A series goes by its confirmed name (the reader's or the catalog's) over a title's guess.
      const name = stack.series ? (sharedSeries(books) ?? stack.name) : stack.name;
      if (home.get(at) !== section.key) {
        const row = elsewhere.get(stack.id) ?? { id: stack.id, name, count: 0, home: home.get(at)!, ...(stack.series ? { series: stack.series } : {}) };
        elsewhere.set(stack.id, { ...row, count: row.count + 1 });
      } else if (!placed.has(stack.id)) {
        placed.add(stack.id);
        items.push(
          stack.series
            ? { kind: "stack", id: stack.id, name, entries: sortEntries(books, "series"), series: stack.series }
            : { kind: "stack", id: stack.id, name, entries: stackOrder(books) },
        );
      }
    }
    layout[section.key] = { items, elsewhere: [...elsewhere.values()] };
  }
  return layout;
}

/**
 * The books of one stack in order: your own order once you've arranged the stack (books
 * added since go last); until then a series in reading order, other Read books in the order
 * you finished them (undated first), and anything else as its section orders it.
 */
export function stackOrder<T extends BookcaseEntry>(entries: readonly T[]): T[] {
  const natural = sharedSeries(entries)
    ? sortEntries(entries, "series")
    : entries.every((e) => e.status === "finished")
      ? [...entries].sort(
          (a, b) => (a.finished_on ?? "").localeCompare(b.finished_on ?? "") || a.updated_at.localeCompare(b.updated_at),
        )
      : byLibraryOrder(sortEntries(entries, "recent"));
  if (!entries.some((e) => (e.stack_position ?? 0) > 0)) return natural;
  const place = (e: T) => ((e.stack_position ?? 0) > 0 ? e.stack_position! : Number.MAX_SAFE_INTEGER);
  return natural.sort((a, b) => place(a) - place(b));
}

/**
 * How one cover of a stack tile stands, `back` counting from the front cover (0). Each one
 * further back is a little smaller, sits a little to the right and leans right on its
 * bottom-right corner, so every cover touches the shelf and the fan stays inside the tile.
 * `scale` and `shift` are shares of the tile's width, `tilt` is in degrees. The iPhone app
 * uses the same numbers (Bookcase.stackFan in ios/Aurora/Shelf/Bookcase.swift).
 */
export function stackFan(back: number): { scale: number; shift: number; tilt: number } {
  return { scale: 0.84 - back * 0.03, shift: back * 0.06, tilt: back * 2.5 };
}

/**
 * A stack cover's CSS transform (with transform-origin at the bottom left): scaled to the
 * bottom-left corner, then turned around its own bottom-right corner, then moved right.
 */
export function stackFanTransform(back: number): string {
  const { scale, shift, tilt } = stackFan(back);
  const pct = (n: number) => `${Math.round(n * 1000) / 10}%`;
  return `translateX(${pct(shift + scale)}) rotate(${tilt}deg) translateX(-${pct(scale)}) scale(${scale})`;
}

/**
 * The years a stack's books were read over, when more than one: "2024–26" (or "1999–2003").
 * Null for a stack read within one year, or with no dated books.
 */
export function stackYears(entries: readonly Pick<BookcaseEntry, "status" | "finished_on">[]): string | null {
  const years = entries.filter((e) => e.status === "finished" && e.finished_on).map((e) => Number(e.finished_on!.slice(0, 4)));
  if (years.length === 0) return null;
  const first = Math.min(...years);
  const last = Math.max(...years);
  if (first === last) return null;
  return Math.floor(first / 100) === Math.floor(last / 100) ? `${first}–${String(last).slice(2)}` : `${first}–${last}`;
}

/**
 * "3 more in your “Dune” stack, under Read in 2026": a section's books that sit in a stack shown
 * in another section. `alone` when the section shows no other books; `homeTitle` is the title
 * of the section the stack is shown in.
 */
export function elsewhereLabel(
  stack: StackElsewhere,
  alone: boolean,
  homeTitle: string | null,
  kind: BookcaseKind | null = null,
  /** Your own Library ("your stack"), not someone's profile ("the stack"). */
  own = true,
): string {
  const count = alone ? countLabel(stack.count, kind) : `${stack.count} more`;
  return `${count} in ${own ? "your" : "the"} “${stack.name}” stack${homeTitle ? `, under ${homeTitle}` : ""}`;
}

/** The series every one of these books is in (by the Series sort's rules), or null. */
export function sharedSeries(entries: readonly BookcaseEntry[]): string | null {
  const placements = entries.map((e) => seriesOf(e));
  const first = placements[0];
  if (!first || !placements.every((p) => p?.key === first.key)) return null;
  // The name as most of them spell it, preferring a confirmed one.
  return placements.find((p) => p!.confirmed)?.name ?? first.name;
}

/** A name for a new stack: the series they share, else the author they share, else "Stack". */
export function stackName(entries: readonly BookcaseEntry[]): string {
  const series = sharedSeries(entries);
  if (series) return series;
  const authors = entries.map((e) => e.book.authors[0]?.trim() || null);
  if (authors[0] && authors.every((a) => a === authors[0])) return authors[0];
  return "Stack";
}

/** What the books of one stack share: their status. Read books can be from different years. */
export function stackGroupKey(e: Pick<BookcaseEntry, "status">): string {
  return e.status;
}

export type DropIntent = "stack" | "before" | "after";

/**
 * Where a book dropped on another lands. Only the direct center of a cover stacks (where
 * stacking applies): the middle 30% across and middle half down. Anywhere else places the
 * book before or after it, by side, so rearranging has wide margins. Rows in a list split top
 * and bottom, stacking in the middle third. `x` and `y` are fractions of the target's size.
 * Mirrors BookDropIntent.at in ios/Aurora/Shelf/BookcaseViews.swift.
 */
export function dropIntent(x: number, y: number, vertical: boolean, canStack: boolean): DropIntent {
  if (vertical) {
    if (canStack && y > 1 / 3 && y < 2 / 3) return "stack";
    return y < 0.5 ? "before" : "after";
  }
  if (canStack && x > 0.35 && x < 0.65 && y > 0.25 && y < 0.75) return "stack";
  return x < 0.5 ? "before" : "after";
}

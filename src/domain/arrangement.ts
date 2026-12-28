/**
 * "Group by" for your own Library: which shelves the bookcase is cut into (years, status,
 * series, authors, your own shelves), the order inside each, and whether every series shows
 * as one stack. Pure TypeScript; the iPhone app mirrors it in ios/Aurora/Shelf/Arrangement.swift.
 * The choice is kept per device (web: a cookie, so the page arrives arranged; iPhone: app
 * settings). A profile's bookcase is arranged the same way by its owner (profile-bookcase.ts).
 * A custom shelf opened on its own still uses the plain sorts in bookcase.ts.
 */

import {
  bookcaseSections,
  byLibraryOrder,
  byReadOrder,
  SORT_NOTES,
  sortEntries,
  STATUS_TITLES,
  USE_MY_ORDER,
  type BookcaseEntry,
  type BookcaseSection,
  type BookcaseSort,
  type BookcaseStatus,
} from "./bookcase";
import { genre, genreOf, genreRank } from "./genres";
import { seriesShelves, type MissingBook } from "./series-shelf";

/** In the order the View menus list them: Status, how a Library and a profile start, first. */
export const ARRANGEMENTS = ["status", "year", "series", "author", "genre", "shelves"] as const;
export type ArrangeBy = (typeof ARRANGEMENTS)[number];

export const ARRANGE_LABELS: Record<ArrangeBy, string> = {
  status: "Status",
  year: "Year read",
  series: "Series",
  author: "Author",
  genre: "Genre",
  shelves: "My shelves",
};

/**
 * The order of the books inside each shelf. "mine" is your own drag-and-drop order: until you
 * move a book, Read books go by when you finished them and the rest by latest change.
 */
export const INSIDE_ORDERS = ["mine", "recent", "title", "rating"] as const;
export type InsideOrder = (typeof INSIDE_ORDERS)[number];

export const INSIDE_ORDER_LABELS: Record<InsideOrder, string> = {
  mine: "My order",
  recent: "Recently updated",
  title: "Title",
  rating: "Rating",
};

export interface LibraryArrangement {
  by: ArrangeBy;
  order: InsideOrder;
  /** Every series with two or more books on a shelf shows as one stack. */
  stackSeries: boolean;
}

/** How a Library starts: one shelf per status, Read books by date read until you move one. */
export const DEFAULT_ARRANGEMENT: LibraryArrangement = { by: "status", order: "mine", stackSeries: false };

/**
 * The orders an arrangement offers. Your own order lives inside a Library section (a status,
 * Read books by year or as one shelf) or a custom shelf, so only those arrangements have it.
 * Series shelves are always in reading order.
 */
export function ordersFor(by: ArrangeBy): readonly InsideOrder[] {
  if (by === "series") return [];
  return by === "year" || by === "status" || by === "shelves" ? INSIDE_ORDERS : INSIDE_ORDERS.filter((o) => o !== "mine");
}

/** The arrangement with an order it offers (falling back to its first), so stale choices still work. */
export function normalizeArrangement(a: LibraryArrangement): LibraryArrangement {
  const orders = ordersFor(a.by);
  return orders.length === 0 || orders.includes(a.order) ? a : { ...a, order: orders[0] };
}

/** Why a book can't be put where it was dropped, and the arrangement where it could. */
export interface OrderOffer {
  /** "Sorted by title", "Grouped by author". */
  why: string;
  button: string;
  arrangement: LibraryArrangement;
  /** The same shelves in My order, so the book can also go where it was dropped. */
  places: boolean;
}

/** Null in My order, where books stay where they're dropped. */
export function orderOffer(a: LibraryArrangement): OrderOffer | null {
  const now = normalizeArrangement(a);
  if (!ordersFor(now.by).includes("mine"))
    return {
      why: `Grouped by ${ARRANGE_LABELS[now.by].toLowerCase()}`,
      button: `Group by ${ARRANGE_LABELS.status}`,
      arrangement: { by: "status", order: "mine", stackSeries: now.stackSeries },
      places: false,
    };
  return now.order === "mine" ? null : { why: SORT_NOTES[now.order], button: USE_MY_ORDER, arrangement: { ...now, order: "mine" }, places: true };
}

export const ARRANGE_COOKIE = "library_arrange";

/** "series.recent.1": what the cookie (and the iPhone setting) holds. Anything unreadable is the default. */
export function parseArrangement(raw: string | null | undefined): LibraryArrangement {
  const [by, order, stack] = (raw ?? "").split(".");
  if (!ARRANGEMENTS.includes(by as ArrangeBy)) return DEFAULT_ARRANGEMENT;
  return normalizeArrangement({
    by: by as ArrangeBy,
    order: INSIDE_ORDERS.includes(order as InsideOrder) ? (order as InsideOrder) : DEFAULT_ARRANGEMENT.order,
    stackSeries: stack === "1",
  });
}

export function serializeArrangement(a: LibraryArrangement): string {
  return `${a.by}.${a.order}.${a.stackSeries ? 1 : 0}`;
}

/** The arrangement that shows what one of the old Library sorts did (old links, the iPhone's saved sort). */
export function arrangementFromSort(sort: BookcaseSort): LibraryArrangement {
  switch (sort) {
    case "custom":
      return { by: "year", order: "mine", stackSeries: false };
    case "recent":
    case "finished":
      return { by: "year", order: "recent", stackSeries: false };
    case "title":
      return { by: "status", order: "title", stackSeries: false };
    case "rating":
      return { by: "status", order: "rating", stackSeries: false };
    case "author":
      return { by: "author", order: "recent", stackSeries: false };
    case "series":
      return { by: "series", order: "recent", stackSeries: false };
  }
}

/** "Year read · series stacked": the arrangement in a few words, for the menu's button. */
export function arrangementSummary(a: LibraryArrangement): string {
  return `${ARRANGE_LABELS[a.by]}${a.stackSeries ? " · series stacked" : ""}`;
}

/** A reader's custom shelf, as the arrangement needs it. */
export interface ArrangeShelf {
  id: string;
  name: string;
  /** Shelf entry ids in the reader's own order. */
  entryIds: readonly string[];
}

/** Section keys the arrangements add to bookcaseSections' ("reading", "finished-2024", "series-…"). */
export const ALL_SERIES_KEY = "series";
export const SINGLE_AUTHORS_KEY = "author-single";
export const NO_GENRE_KEY = "genre-none";
export const UNSHELVED_KEY = "unshelved";

/**
 * Books in one of the plain orders. "Recently updated" leads with what you finished last for
 * Read books (as the year shelves do) and with the latest change for the rest.
 */
function inOrder<T extends BookcaseEntry>(list: readonly T[], order: InsideOrder): T[] {
  if (order === "title" || order === "rating") return sortEntries(list, order);
  return list.every((e) => e.status === "finished") ? sortEntries(list, "finished") : sortEntries(list, "recent");
}

function authorOf(e: BookcaseEntry): string {
  return e.book.authors[0]?.trim() ?? "";
}

/** "Le Guin Ursula K. Le Guin": authors by last name, as the Author sort does. */
function authorSortKey(name: string): string {
  return `${name.split(/\s+/).pop() ?? ""} ${name}`.toLowerCase();
}

/**
 * One of the shelves every arrangement keeps (Reading now, Want to read, Didn't finish), or
 * nothing when it has no books. "My order" is your own order within the shelf.
 */
function statusShelf<T extends BookcaseEntry>(entries: readonly T[], status: BookcaseStatus, order: InsideOrder): BookcaseSection<T>[] {
  const list = entries.filter((e) => e.status === status);
  if (list.length === 0) return [];
  const sorted = order === "mine" ? byLibraryOrder(sortEntries(list, "recent")) : inOrder(list, order);
  return [{ key: status, title: STATUS_TITLES[status], entries: sorted }];
}

/**
 * Your Library cut into shelves by an arrangement. Empty shelves are left out.
 *
 * Every arrangement keeps Reading now first and Want to read and Didn't finish last, each
 * its own shelf: what you arrange by is how the books you've READ are cut, so the books you
 * only want to read never mix in with them.
 * - year: Read in each year (newest first).
 * - status: Read as one shelf; in your own order it goes by date read until you move a book
 *   (byReadOrder; the place is the book's read_position, apart from its place within a year).
 * - series: a shelf per series in reading order, or with `stackSeries` one "Series" shelf whose
 *   series each show as a stack (see libraryLayout); then the books in no series. A series
 *   shelf's "2 of 5 read · Next up" line and "+ Add" slots still count every book of the
 *   series you have, whatever its status.
 * - author: a shelf per author with two or more books, most books first; then the rest.
 * - genre: a shelf per genre (see genreOf: your own pick for the copy, else the catalog's),
 *   most books first; then the books with no genre yet.
 * - shelves: your custom shelves in your order, each with every book you put on it whatever
 *   its status (a book on two shelves shows on both); the status shelves then hold only the
 *   books on no shelf.
 */
export function arrangedSections<T extends BookcaseEntry & { id: string }>(
  entries: readonly T[],
  arrangement: LibraryArrangement,
  opts: { missing?: Record<string, MissingBook[]>; shelves?: readonly ArrangeShelf[] } = {},
): BookcaseSection<T>[] {
  const { by, order, stackSeries } = normalizeArrangement(arrangement);
  const isRead = (e: T) => e.status === "finished";
  const read = entries.filter(isRead);
  /** The Read shelves of an arrangement between the shelves every arrangement keeps. */
  // Series shelves have no order of their own; the shelves around them lead with the latest.
  const kept: InsideOrder = by === "series" && order !== "mine" ? "recent" : order;
  const around = (shelves: BookcaseSection<T>[], from: readonly T[] = entries): BookcaseSection<T>[] => [
    ...statusShelf(from, "reading", kept),
    ...shelves,
    ...statusShelf(from, "want_to_read", kept),
    ...statusShelf(from, "did_not_finish", kept),
  ];
  switch (by) {
    case "year": {
      if (order === "mine") return bookcaseSections(entries, "custom");
      const sections = bookcaseSections(entries, "recent");
      return order === "recent" ? sections : sections.map((s) => ({ ...s, entries: sortEntries(s.entries, order) }));
    }
    case "status": {
      if (order === "mine") {
        const shelf = byReadOrder(sortEntries(read, "finished"));
        return around(shelf.length > 0 ? [{ key: "finished", title: STATUS_TITLES.finished, entries: shelf }] : []);
      }
      const statuses: BookcaseStatus[] = ["reading", "finished", "want_to_read", "did_not_finish"];
      return statuses
        .map((status) => ({ key: status, title: STATUS_TITLES[status], entries: inOrder(entries.filter((e) => e.status === status), order) }))
        .filter((s) => s.entries.length > 0);
    }
    case "series": {
      // Summaries and gaps come from every book of a series; the shelves show the Read ones.
      const all = seriesShelves(entries, opts.missing);
      const series = all.series.map((s) => ({ ...s, entries: s.entries.filter(isRead) })).filter((s) => s.entries.length > 0);
      const standalone = all.standalone.filter(isRead);
      const sections: BookcaseSection<T>[] = [];
      if (stackSeries) {
        if (series.length > 0) {
          sections.push({
            key: ALL_SERIES_KEY,
            title: "Series",
            entries: series.flatMap((s) => s.entries),
            count: `${series.length} series`,
          });
        }
      } else {
        sections.push(
          ...series.map((s) => ({ key: `series-${s.key}`, title: s.name, entries: s.entries, series: { key: s.key, summary: s.summary, missing: s.missing } })),
        );
      }
      if (standalone.length > 0) {
        sections.push({ key: "standalone", title: series.length > 0 ? "Not in a series" : "No series found yet", entries: standalone });
      }
      return around(sections);
    }
    case "author": {
      const groups = new Map<string, T[]>();
      for (const e of read) {
        const name = authorOf(e);
        groups.set(name.toLowerCase(), [...(groups.get(name.toLowerCase()) ?? []), e]);
      }
      const shelves = [...groups.entries()]
        .filter(([key, list]) => key !== "" && list.length >= 2)
        .map(([key, list]) => ({ key, name: authorOf(list[0]), list }))
        .sort((a, b) => b.list.length - a.list.length || authorSortKey(a.name).localeCompare(authorSortKey(b.name)));
      const sections: BookcaseSection<T>[] = shelves.map((s) => ({
        key: `author-${s.key.replace(/[^\p{L}\p{N}]+/gu, "-")}`,
        title: s.name,
        entries: inOrder(s.list, order),
      }));
      const shelved = new Set(shelves.flatMap((s) => s.list.map((e) => e.id)));
      const rest = read.filter((e) => !shelved.has(e.id));
      if (rest.length > 0) {
        sections.push({ key: SINGLE_AUTHORS_KEY, title: shelves.length > 0 ? "One book each" : "Authors", entries: inOrder(rest, order) });
      }
      return around(sections);
    }
    case "genre": {
      const groups = new Map<string, T[]>();
      const none: T[] = [];
      for (const e of read) {
        const slug = genreOf(e);
        if (slug) groups.set(slug, [...(groups.get(slug) ?? []), e]);
        else none.push(e);
      }
      const sections: BookcaseSection<T>[] = [...groups.entries()]
        .sort((a, b) => b[1].length - a[1].length || genreRank(a[0]) - genreRank(b[0]))
        .map(([slug, list]) => ({ key: `genre-${slug}`, title: genre(slug)?.label ?? slug, entries: inOrder(list, order) }));
      if (none.length > 0) {
        sections.push({ key: NO_GENRE_KEY, title: sections.length > 0 ? "No genre yet" : "No genres found yet", entries: inOrder(none, order) });
      }
      return around(sections);
    }
    case "shelves": {
      const byId = new Map(entries.map((e) => [e.id, e]));
      const sections: BookcaseSection<T>[] = [];
      const shelved = new Set<string>();
      for (const shelf of opts.shelves ?? []) {
        const own = shelf.entryIds.map((id) => byId.get(id)).filter((e): e is T => !!e);
        if (own.length === 0) continue;
        own.forEach((e) => shelved.add(e.id));
        sections.push({ key: `shelf-${shelf.id}`, title: shelf.name, entries: order === "mine" ? own : inOrder(own, order) });
      }
      // Your shelves hold what you put on them; the status shelves get the books on none.
      const rest = entries.filter((e) => !shelved.has(e.id));
      const unshelved = rest.filter(isRead);
      if (unshelved.length > 0) {
        sections.push({
          key: UNSHELVED_KEY,
          title: sections.length > 0 ? "Not on a shelf" : "No shelves yet",
          entries: inOrder(unshelved, order === "mine" ? "recent" : order),
        });
      }
      return around(sections, rest);
    }
  }
}

/**
 * "Arrange by" for your own Library: which shelves the bookcase is cut into (years, status,
 * series, authors, your own shelves), the order inside each, and whether every series shows
 * as one stack. Pure TypeScript; the iPhone app mirrors it in ios/Aurora/Shelf/Arrangement.swift.
 * The choice is kept per device (web: a cookie, so the page arrives arranged; iPhone: app
 * settings). A custom shelf opened on its own and someone else's profile still use the
 * plain sorts in bookcase.ts.
 */

import {
  bookcaseSections,
  sortEntries,
  STATUS_TITLES,
  type BookcaseEntry,
  type BookcaseSection,
  type BookcaseSort,
  type BookcaseStatus,
} from "./bookcase";
import { seriesShelves, type MissingBook } from "./series-shelf";

export const ARRANGEMENTS = ["year", "status", "series", "author", "shelves"] as const;
export type ArrangeBy = (typeof ARRANGEMENTS)[number];

export const ARRANGE_LABELS: Record<ArrangeBy, string> = {
  year: "Year read",
  status: "Status",
  series: "Series",
  author: "Author",
  shelves: "My shelves",
};

/** The order of the books inside each shelf. "mine" is your own drag-and-drop order. */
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

export const DEFAULT_ARRANGEMENT: LibraryArrangement = { by: "year", order: "mine", stackSeries: false };

/**
 * The orders an arrangement offers. Your own order lives inside a Library section (a status,
 * Read books by year) or a custom shelf, so only those arrangements have it. Series shelves
 * are always in reading order.
 */
export function ordersFor(by: ArrangeBy): readonly InsideOrder[] {
  if (by === "series") return [];
  return by === "year" || by === "shelves" ? INSIDE_ORDERS : INSIDE_ORDERS.filter((o) => o !== "mine");
}

/** The arrangement with an order it offers (falling back to its first), so stale choices still work. */
export function normalizeArrangement(a: LibraryArrangement): LibraryArrangement {
  const orders = ordersFor(a.by);
  return orders.length === 0 || orders.includes(a.order) ? a : { ...a, order: orders[0] };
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
 * Your Library cut into shelves by an arrangement. Empty shelves are left out.
 * - year: Reading now, Read in each year (newest first), Want to read, Didn't finish.
 * - status: the same with Read as one shelf.
 * - series: a shelf per series in reading order, or with `stackSeries` one "Series" shelf whose
 *   series each show as a stack (see libraryLayout); then the books in no series.
 * - author: a shelf per author with two or more books, most books first; then the rest.
 * - shelves: your custom shelves in your order (a book on two shelves shows on both); then
 *   the books on none.
 */
export function arrangedSections<T extends BookcaseEntry & { id: string }>(
  entries: readonly T[],
  arrangement: LibraryArrangement,
  opts: { missing?: Record<string, MissingBook[]>; shelves?: readonly ArrangeShelf[] } = {},
): BookcaseSection<T>[] {
  const { by, order, stackSeries } = normalizeArrangement(arrangement);
  switch (by) {
    case "year": {
      if (order === "mine") return bookcaseSections(entries, "custom");
      const sections = bookcaseSections(entries, "recent");
      return order === "recent" ? sections : sections.map((s) => ({ ...s, entries: sortEntries(s.entries, order) }));
    }
    case "status": {
      const statuses: BookcaseStatus[] = ["reading", "finished", "want_to_read", "did_not_finish"];
      return statuses
        .map((status) => ({ key: status, title: STATUS_TITLES[status], entries: inOrder(entries.filter((e) => e.status === status), order) }))
        .filter((s) => s.entries.length > 0);
    }
    case "series": {
      if (!stackSeries) return bookcaseSections(entries, "series", opts.missing);
      const { series, standalone } = seriesShelves(entries, opts.missing);
      const sections: BookcaseSection<T>[] = [];
      if (series.length > 0) {
        sections.push({
          key: ALL_SERIES_KEY,
          title: "Series",
          entries: series.flatMap((s) => s.entries),
          count: `${series.length} series`,
        });
      }
      if (standalone.length > 0) {
        sections.push({ key: "standalone", title: series.length > 0 ? "Not in a series" : "No series found yet", entries: standalone });
      }
      return sections;
    }
    case "author": {
      const groups = new Map<string, T[]>();
      for (const e of entries) {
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
      const rest = entries.filter((e) => !shelved.has(e.id));
      if (rest.length > 0) {
        sections.push({ key: SINGLE_AUTHORS_KEY, title: shelves.length > 0 ? "One book each" : "Authors", entries: inOrder(rest, order) });
      }
      return sections;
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
      const rest = entries.filter((e) => !shelved.has(e.id));
      if (rest.length > 0) {
        sections.push({
          key: UNSHELVED_KEY,
          title: sections.length > 0 ? "Not on a shelf" : "No shelves yet",
          entries: inOrder(rest, order === "mine" ? "recent" : order),
        });
      }
      return sections;
    }
  }
}

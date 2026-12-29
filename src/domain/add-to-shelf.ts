import { matchLibrary, MIN_QUERY, type LibraryItem } from "./search";

/** A book in your library, as little of it as "Add books" needs. */
export interface ShelfPick {
  id: string;
  status: string;
  book: { title: string; authors: string[]; series_name?: string | null; cover: string | null };
}

/** How many of your books show before you type. Typing finds the rest. */
export const PICKS_SHOWN = 30;

/**
 * Your own books in "Add books" on an open shelf. Before you type: the ones that weren't on the
 * shelf when it opened, latest first, and they stay put as you add them. Typed: every book of
 * yours that fits, on the shelf or not, so a book that's there already says so.
 * `fromCatalog` are books added a moment ago from the results under these: they keep their row there.
 * The iPhone app's is AddToShelf.swift, with the same cases tested.
 */
export function libraryPicks<T extends { id: string; book: LibraryItem }>(
  query: string,
  entries: readonly T[],
  { opened, fromCatalog }: { opened: ReadonlySet<string>; fromCatalog: ReadonlySet<string> },
): T[] {
  const mine = entries.filter((e) => !fromCatalog.has(e.id));
  if (query.trim().length < MIN_QUERY) return mine.filter((e) => !opened.has(e.id)).slice(0, PICKS_SHOWN);
  return matchLibrary(query, mine);
}

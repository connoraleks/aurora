/**
 * Series on Discover: nobody is pointed at book 7 of a series they haven't started, or have
 * only read five books of. The card becomes the book they'd read next instead: the first one
 * for a newcomer, the one after the furthest they've got for somebody partway through.
 *
 * Pure rules, tested without a database. Finding the book itself is in src/lib/discovery.ts,
 * so the website and the iPhone app (which asks /api/v1/discover) always agree.
 */

import { keysFor, lovedBy, seriesHint, seriesKey, skipsAhead, type SeriesHint, type Suggestion, type SuggestionPerson } from "./discovery";
import { seriesOf, titleSeries, type SeriesPlacement, type SeriesSource } from "./series-shelf";

export interface SeriesRead {
  name: string;
  author: string | null;
  /** How many books the series has, when the catalog knows. */
  count: number | null;
  /** They're in the middle of the furthest book. */
  reading: boolean;
  updatedAt: string;
}

/**
 * How far a reader has got in each series, by seriesKey: the furthest book they've finished or
 * are reading. A book counts for the series the reader filed it under and for the one the
 * catalog says, so renaming a series doesn't make somebody look new to it. `info` holds the
 * series to continue, without the books they said are in no series.
 */
export function seriesReached<T extends SeriesSource & { id: string }>(
  shelf: readonly T[],
): { progress: Map<string, number>; info: Map<string, SeriesRead> } {
  const titled = titleSeries(shelf);
  const progress = new Map<string, number>();
  const info = new Map<string, SeriesRead>();
  for (const e of shelf) {
    if (e.status !== "finished" && e.status !== "reading") continue;
    const catalog = { ...e, series_name: null, series_position: null, title_series: null };
    const own = seriesOf({ ...e, title_series: titled.get(e.id) ?? null });
    const places = [own, seriesOf({ ...catalog, title_series: titled.get(e.id) ?? null }), seriesOf(catalog)];
    for (const p of places) {
      if (!p) continue;
      const position = p.position ?? titlePosition(e, p);
      if (!position || (progress.get(p.key) ?? 0) >= position) continue;
      progress.set(p.key, position);
      if (p === own)
        info.set(p.key, {
          name: p.name,
          author: e.book.authors?.[0] ?? null,
          count: p.count,
          reading: e.status === "reading",
          updatedAt: e.updated_at,
        });
    }
  }
  return { progress, info };
}

/** The number a title gives, for a book whose series is known without its place in it. */
function titlePosition(entry: SeriesSource, place: SeriesPlacement): number | null {
  const hint = seriesHint(entry.book.title, entry.book.subtitle ?? null);
  return hint && (!hint.name || seriesKey(hint.name) === place.key) ? hint.position : null;
}

/** The book of a series to read next: book 1, or the whole number after the furthest one read. */
export const nextPosition = (reached: number | undefined): number => Math.floor(reached ?? 0) + 1;

export interface SeriesStep {
  name: string;
  position: number;
  /** They've read none of it, so this is where to start. */
  start: boolean;
}

/** One series and place: what a found book is kept under. */
export const stepKey = (step: Pick<SeriesStep, "name" | "position">) => `${seriesKey(step.name)}|${step.position}`;

/**
 * What to suggest instead of a book that skips ahead. Null when the book itself is fine: not in
 * a series, a first book, or the reader's next one. A number with no series to it ("Volume 4")
 * has no name to look under, so its step finds nothing and the book is left out.
 */
export function stepFor(series: SeriesHint | null, progress: Map<string, number>): SeriesStep | null {
  if (!skipsAhead(series, progress)) return null;
  const name = series!.name ?? "";
  const reached = name ? progress.get(seriesKey(name)) : undefined;
  return { name, position: nextPosition(reached), start: reached === undefined };
}

const sameBook = (a: Suggestion, b: Suggestion) => {
  const keys = new Set(keysFor(a.candidate.openLibraryId, a.candidate.title, a.candidate.authors));
  return (!!a.bookId && a.bookId === b.bookId) || keysFor(b.candidate.openLibraryId, b.candidate.title, b.candidate.authors).some((k) => keys.has(k));
};

/** "Book 1 of The Dark Tower", or "Book 6 of Dungeon Crawler Carl, next for you". */
export const stepReason = (step: SeriesStep) => `Book ${step.position} of ${step.name}${step.start ? "" : ", next for you"}`;

/** "Book 1 of a series Maya loves", "Next for you in a series Maya and Sam love". */
export function lovedSeriesReason(people: SuggestionPerson[], step: SeriesStep): string {
  if (people.length === 0) return stepReason(step);
  return `${step.start ? "Book 1 of" : "Next for you in"} a series ${lovedBy(people)} ${people.length === 1 ? "loves" : "love"}`;
}

/** "Maya loves this series": the small print when the book is already under Continue your series. */
export const lovesSeries = (people: SuggestionPerson[]) => `${lovedBy(people)} ${people.length === 1 ? "loves" : "love"} this series`;

/**
 * Swaps every book that skips ahead for the reader's step in that series (`found`, by stepKey),
 * and leaves it out when that book couldn't be found. Several books of one series come down to
 * one card, naming everybody who loved any of them. `reasonFor` words a swapped card.
 */
export function swapSkips(
  items: readonly Suggestion[],
  seriesFor: (s: Suggestion) => SeriesHint | null,
  progress: Map<string, number>,
  found: Map<string, Suggestion | null>,
  reasonFor: (step: SeriesStep, from: Suggestion, people: SuggestionPerson[]) => string = stepReason,
): Suggestion[] {
  const out: Suggestion[] = [];
  /** The cards that stand in for another book, and how to word them again as people join. */
  const swapped = new Map<Suggestion, (people: SuggestionPerson[]) => string>();
  for (const item of items) {
    const step = stepFor(seriesFor(item), progress);
    const book = step ? found.get(stepKey(step)) : null;
    if (step && !book) continue;
    const target = step && book && !sameBook(book, item) ? book : item;
    const at = out.findIndex((s) => sameBook(s, target));
    const there = out[at];
    if (target === item) {
      // The book itself, after another of its series already became it: its own facts win.
      const word = there && swapped.get(there);
      if (!there) out.push(item);
      else if (word) {
        const people = together(item.people, there.people);
        out[at] = { ...item, people, reason: people.length > item.people.length ? word(people) : item.reason };
      }
      continue;
    }
    const people = together(there?.people ?? [], item.people);
    if (there && people.length === there.people.length) continue;
    const word = (who: SuggestionPerson[]) => reasonFor(step!, item, who);
    const card: Suggestion = { ...(there ?? { ...target, rating: null }), people, reason: word(people) };
    swapped.set(card, word);
    if (there) out[at] = card;
    else out.push(card);
  }
  return out;
}

/** Everybody once, in order. */
function together(a: SuggestionPerson[], b: SuggestionPerson[]): SuggestionPerson[] {
  const names = new Set(a.map((p) => p.username));
  return [...a, ...b.filter((p) => !names.has(p.username))];
}

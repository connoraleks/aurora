/**
 * "Sort by Series" in the Library: which series each book belongs to, one shelf per series
 * in reading order, and the "2 of 5 read · Next up" line. Pure TypeScript, mirrored on the
 * iPhone in ios/Aurora/Shelf/SeriesShelf.swift.
 *
 * Where a book's series comes from, first match wins:
 * 1. The reader's own fix for their copy (user_books.series_name; '' means "not in a series").
 * 2. The catalog (books.series_*, filled by a Hardcover import).
 * 3. The title or subtitle, when it says so ("Words of Radiance (The Stormlight Archive, #2)").
 *
 * One more, worked out across a whole library (titleSeries): a book named after a series the
 * reader has other books of ("The Three-Body Problem") is that series' first book, even when
 * the catalog doesn't say so, and brings along the books filed under another name for the
 * same series. Only the reader's own fix outranks it.
 */

import { seriesHint, seriesKey } from "./discovery";
import { wholePercent } from "./progress";

export interface SeriesSource {
  status: string;
  progress_percent?: number | null;
  updated_at: string;
  /** The reader's fix for their copy. null/undefined: use the book's. */
  series_name?: string | null;
  series_position?: number | string | null;
  /** The series it's named after, set for a whole library by withTitleSeries. */
  title_series?: TitleSeries | null;
  book: {
    title: string;
    subtitle?: string | null;
    authors?: readonly string[];
    series_name?: string | null;
    series_position?: number | string | null;
    series_count?: number | null;
  };
}

/** The series a book joins because it carries the series' name (see titleSeries). */
export interface TitleSeries {
  name: string;
  position: number | null;
  /** How many books the catalog gives the series under its other name. */
  count?: number | null;
}

export interface SeriesPlacement {
  /** seriesKey(name): books whose names differ only in "The" or "Series" land together. */
  key: string;
  name: string;
  position: number | null;
  /** How many books the series has, when the catalog knows. */
  count: number | null;
  /** True when the name came from the reader or the catalog rather than a title guess. */
  confirmed: boolean;
}

function num(value: number | string | null | undefined): number | null {
  if (value == null || value === "") return null;
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? n : null;
}

export function seriesOf(entry: SeriesSource): SeriesPlacement | null {
  const named = entry.series_name == null ? entry.title_series : null;
  if (named) {
    const key = seriesKey(named.name);
    if (key) return { key, name: named.name, position: named.position, count: named.count ?? null, confirmed: false };
  }
  return statedSeriesOf(entry);
}

/** The series a book says it's in by itself: the reader's fix, the catalog, then its title's hint. */
function statedSeriesOf(entry: SeriesSource): SeriesPlacement | null {
  const book = entry.book;
  const catalogName = book.series_name?.trim() || null;
  const own = entry.series_name;
  if (own != null) {
    const name = own.trim();
    if (!name) return null;
    const key = seriesKey(name);
    if (!key) return null;
    const sameAsCatalog = catalogName != null && seriesKey(catalogName) === key;
    return {
      key,
      name,
      position: num(entry.series_position) ?? (sameAsCatalog ? num(book.series_position) : null),
      count: sameAsCatalog ? (book.series_count ?? null) : null,
      confirmed: true,
    };
  }
  if (catalogName) {
    const key = seriesKey(catalogName);
    if (key)
      return {
        key,
        name: catalogName,
        position: num(book.series_position),
        count: book.series_count ?? null,
        confirmed: true,
      };
  }
  const hint = seriesHint(book.title, book.subtitle ?? null);
  if (hint?.name) {
    const key = seriesKey(hint.name);
    if (key) return { key, name: hint.name, position: hint.position, count: null, confirmed: false };
  }
  return null;
}

/**
 * Books that belong to a series because they carry its name: "The Three-Body Problem" next to
 * "The Dark Forest (The Three-Body Problem Series, 2)". A series is usually named after its
 * first book, and catalogs often leave that book without a series (or file it under another
 * name, "Remembrance of Earth's Past"), so it went missing from the series' shelf.
 *
 * A book joins when its title is the name of a series the library has other books of, one of
 * them by the same author, unless the reader fixed its series themselves. It becomes book 1 if
 * nothing else is. When it already sits in another series with more of the reader's books, the
 * two are one series under two names if it is book 1 there and no number is taken twice: all of
 * those books join. Otherwise the catalog's series stands.
 * By entry id. Mirrored by SeriesShelf.titleSeries in ios/Aurora/Shelf/SeriesShelf.swift.
 */
export function titleSeries<T extends SeriesSource & { id: string }>(entries: readonly T[]): Map<string, TitleSeries> {
  const stated = entries.map((entry) => ({ entry, placement: statedSeriesOf(entry) }));
  const groups = new Map<string, { entry: T; placement: SeriesPlacement }[]>();
  for (const { entry, placement } of stated) {
    if (placement) groups.set(placement.key, [...(groups.get(placement.key) ?? []), { entry, placement }]);
  }
  const authors = (e: T) => (e.book.authors ?? []).map((a) => a.trim().toLowerCase()).filter(Boolean);
  const found = new Map<string, TitleSeries>();
  for (const { entry, placement } of stated) {
    if (entry.series_name != null) continue;
    const key = seriesKey(entry.book.title);
    const members = key ? groups.get(key) : undefined;
    if (!members || placement?.key === key) continue;
    const mine = authors(entry);
    if (!members.some((m) => authors(m.entry).some((a) => mine.includes(a)))) continue;
    const name = (members.find((m) => m.placement.confirmed) ?? members[0]).placement.name;
    const filed = placement ? (groups.get(placement.key) ?? []) : [];
    if (placement && filed.length > 1) {
      if (!sameSeries(placement, filed, members)) continue;
      const count = Math.max(0, ...filed.map((f) => f.placement.count ?? 0)) || null;
      for (const f of filed) found.set(f.entry.id, { name, position: f.placement.position, count });
      continue;
    }
    found.set(entry.id, { name, position: members.some((m) => m.placement.position === 1) ? null : 1 });
  }
  return found;
}

type Filed = { entry: SeriesSource; placement: SeriesPlacement };

/**
 * Whether the series a book is filed in (`filed`) is the one named after that book (`members`)
 * under another name: the book is its first, every book in it has a number of its own, none of
 * them taken in the other, and the reader hasn't put a copy in it themselves.
 */
function sameSeries(first: SeriesPlacement, filed: readonly Filed[], members: readonly Filed[]): boolean {
  if (first.position !== 1 || filed.some((f) => f.placement.position == null || f.entry.series_name != null)) return false;
  const numbers = [...filed, ...members].map((f) => f.placement.position).filter((p) => p != null);
  return new Set(numbers).size === numbers.length;
}

/** A library's entries, each marked with the series it's named after (see titleSeries). */
export function withTitleSeries<T extends SeriesSource & { id: string }>(entries: readonly T[]): T[] {
  const found = titleSeries(entries);
  return found.size === 0 ? [...entries] : entries.map((e) => (found.has(e.id) ? { ...e, title_series: found.get(e.id) } : e));
}

/**
 * The genre each series' spines follow, by series key: the one most of the reader's books in it
 * have (the first by name when tied). Catalogs often file one book of a series differently, and a
 * series' spines match.
 */
export function seriesGenres<T extends SeriesSource>(entries: readonly T[], genreOf: (entry: T) => string | null): Map<string, string> {
  const counts = new Map<string, Map<string, number>>();
  for (const entry of entries) {
    const key = seriesOf(entry)?.key;
    const genre = genreOf(entry);
    if (!key || !genre) continue;
    const seen = counts.get(key) ?? new Map<string, number>();
    seen.set(genre, (seen.get(genre) ?? 0) + 1);
    counts.set(key, seen);
  }
  return new Map([...counts].map(([key, seen]) => [key, [...seen].reduce((a, b) => (b[1] > a[1] || (b[1] === a[1] && b[0] < a[0]) ? b : a))[0]]));
}

/** A book of the series in the catalog that isn't in the reader's library. */
export interface MissingBook {
  id: string;
  title: string;
  cover_url: string | null;
  position: number | null;
}

export interface SeriesShelf<T> {
  key: string;
  /** Every key its books go by, its own first: more than one when the catalog has two names for it. */
  keys: string[];
  name: string;
  /** In reading order: by number, unnumbered last, then by title. */
  entries: T[];
  /** Catalog books of the series the reader doesn't have, in order. */
  missing: MissingBook[];
  /** "2 of 5 read · Next up: Oathbringer" */
  summary: string;
}

const byTitle = (a: string, b: string) =>
  a.replace(/^(the|a|an)\s+/i, "").localeCompare(b.replace(/^(the|a|an)\s+/i, ""));

/** "2 of 5 read · Next up: Oathbringer" for one series shelf. */
export function seriesSummary<T extends SeriesSource>(
  entries: readonly { entry: T; position: number | null }[],
  missing: readonly MissingBook[],
  count: number | null,
): string {
  const read = entries.filter((e) => e.entry.status === "finished").length;
  const highest = Math.max(0, ...entries.map((e) => e.position ?? 0), ...missing.map((m) => m.position ?? 0));
  const total = Math.max(
    count ?? 0,
    Number.isInteger(highest) ? highest : Math.floor(highest),
    entries.length + missing.length,
  );
  const parts = [`${read} of ${total} read`];
  if (read >= total) return `${parts[0]} · Series finished`;

  type Slot = { position: number | null; title: string; entry?: T };
  const slots: Slot[] = [
    ...entries.map((e) => ({ position: e.position, title: e.entry.book.title, entry: e.entry })),
    ...missing.map((m) => ({ position: m.position, title: m.title })),
  ].sort((a, b) => (a.position ?? 1e9) - (b.position ?? 1e9) || byTitle(a.title, b.title));
  const reading = slots.find((s) => s.entry?.status === "reading");
  if (reading) {
    const pct = wholePercent(Number(reading.entry?.progress_percent ?? 0));
    parts.push(`Reading ${reading.title}${pct > 0 ? ` (${pct}%)` : ""}`);
  } else {
    const next = slots.find((s) => !s.entry || s.entry.status === "want_to_read");
    if (next) parts.push(`Next up: ${next.position != null ? `#${next.position} ` : ""}${next.title}`);
  }
  return parts.join(" · ");
}

/**
 * The library as series shelves plus everything else. A series with a book being read comes
 * first, then the most recently touched. `missing` maps a series key to catalog books the
 * reader doesn't own yet (their own Library only; leave it out on a friend's profile).
 */
export function seriesShelves<T extends SeriesSource>(
  entries: readonly T[],
  missing: Record<string, MissingBook[]> = {},
): { series: SeriesShelf<T>[]; standalone: T[] } {
  const groups = new Map<
    string,
    {
      names: { name: string; confirmed: boolean }[];
      keys: Set<string>;
      count: number | null;
      items: { entry: T; position: number | null }[];
    }
  >();
  const standalone: T[] = [];
  for (const entry of entries) {
    const placement = seriesOf(entry);
    if (!placement) {
      standalone.push(entry);
      continue;
    }
    const group = groups.get(placement.key) ?? { names: [], keys: new Set([placement.key]), count: null, items: [] };
    group.names.push({ name: placement.name, confirmed: placement.confirmed });
    group.keys.add(statedSeriesOf(entry)?.key ?? placement.key);
    group.count = Math.max(group.count ?? 0, placement.count ?? 0) || null;
    group.items.push({ entry, position: placement.position });
    groups.set(placement.key, group);
  }

  const series = [...groups.entries()].map(([key, group]) => {
    const items = group.items.sort(
      (a, b) => (a.position ?? 1e9) - (b.position ?? 1e9) || byTitle(a.entry.book.title, b.entry.book.title),
    );
    const owned = new Set(items.map((i) => i.position).filter((p): p is number => p != null));
    const ownedTitles = new Set(items.map((i) => i.entry.book.title.toLowerCase()));
    const keys = [...group.keys];
    const gaps = keys
      .flatMap((k) => missing[k] ?? [])
      .filter((m) => !(m.position != null && owned.has(m.position)) && !ownedTitles.has(m.title.toLowerCase()))
      .sort((a, b) => (a.position ?? 1e9) - (b.position ?? 1e9) || byTitle(a.title, b.title));
    const name = (group.names.find((n) => n.confirmed) ?? group.names[0]).name;
    const latest = items.reduce((max, i) => (i.entry.updated_at > max ? i.entry.updated_at : max), "");
    return {
      shelf: {
        key,
        keys,
        name,
        entries: items.map((i) => i.entry),
        missing: gaps,
        summary: seriesSummary(items, gaps, group.count),
      },
      reading: items.some((i) => i.entry.status === "reading"),
      latest,
    };
  });
  series.sort(
    (a, b) =>
      Number(b.reading) - Number(a.reading) || b.latest.localeCompare(a.latest) || byTitle(a.shelf.name, b.shelf.name),
  );

  return {
    series: series.map((s) => s.shelf),
    standalone: [...standalone].sort((a, b) => b.updated_at.localeCompare(a.updated_at)),
  };
}

/** The per-copy fix form's input: a series name and number, or "not in a series". */
export function parseSeriesFix(input: {
  mode: string;
  name?: string | null;
  position?: string | null;
}): SeriesFix | { error: string } {
  if (input.mode === "reset") return { series_name: null, series_position: null };
  if (input.mode === "none") return { series_name: "", series_position: null };
  const name = (input.name ?? "").trim().replace(/\s+/g, " ");
  if (!name) return { error: "Give the series a name, or clear its number too." };
  if (name.length > 120) return { error: "Keep the series name under 120 characters." };
  const raw = (input.position ?? "").trim().replace(/^#/, "");
  if (!raw) return { series_name: name, series_position: null };
  const position = Number(raw);
  if (!Number.isFinite(position) || position <= 0 || position >= 10000)
    return { error: "The number should be like 1, 2 or 2.5." };
  return { series_name: name, series_position: Math.round(position * 100) / 100 };
}

type SeriesFix = { series_name: string | null; series_position: number | null };

/** The series a copy would show without the reader's own fix. */
export function bookSeries(entry: SeriesSource): SeriesPlacement | null {
  return seriesOf({ ...entry, series_name: null, series_position: null });
}

/**
 * What saving the Edit details form does to the copy's series: null leaves it alone. Only a
 * series that was changed is written, so saving a genre never turns a guess from the title
 * into the reader's own pick; typing the book's own series back in goes back to following it.
 */
export function seriesEdit(entry: SeriesSource, typed: { name: string; position: string }): SeriesFix | { error: string } | null {
  const name = typed.name.trim().replace(/\s+/g, " ");
  const position = typed.position.trim().replace(/^#/, "");
  const is = (placement: SeriesPlacement | null) =>
    name === (placement?.name ?? "") && position === (placement?.position != null ? String(placement.position) : "");
  if (is(seriesOf(entry))) return null;
  const book = bookSeries(entry);
  if (is(book)) return parseSeriesFix({ mode: "reset" });
  if (!name && !position) return parseSeriesFix({ mode: "none" });
  return parseSeriesFix({ mode: "set", name, position });
}

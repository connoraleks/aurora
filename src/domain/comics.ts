import { counted } from "./words";
/**
 * Comics: issue numbers, kinds, and Metron (https://metron.cloud) responses turned into the
 * shapes the app uses. Pure functions, so they're unit-tested without the network.
 * Mirrored in ios/Aurora/Domain/Comics.swift.
 */

export const COMIC_KINDS = ["issue", "collected", "graphic_novel", "manga"] as const;
export type ComicKind = (typeof COMIC_KINDS)[number];

export const COMIC_KIND_LABEL: Record<ComicKind, string> = {
  issue: "Single issue",
  collected: "Collected edition",
  graphic_novel: "Graphic novel",
  manga: "Manga volume",
};

/** A Metron series as the search list shows it. */
export interface ComicSeries {
  metronSeriesId: string;
  /** "Saga (2012)": the year keeps two runs of the same name apart. */
  name: string;
  publisher: string | null;
  yearBegan: number | null;
  yearEnd: number | null;
  issueCount: number | null;
  /** What adding from this series makes: a single issue, or a trade/hardcover/graphic novel. */
  kind: ComicKind;
  seriesType: string | null;
}

/** One issue (or collected volume) of a series, ready to add like a book. */
export interface ComicIssue {
  metronId: string;
  metronSeriesId: string;
  seriesName: string;
  number: string;
  /** Sort position from the number: "12" → 12, "1.5" → 1.5, "Annual 1" → null. */
  position: number | null;
  title: string;
  coverUrl: string | null;
  publishedYear: number | null;
  storeDate: string | null;
  kind: ComicKind;
  pageCount: number | null;
  authors: string[];
  isbn13: string | null;
  /** For a collected edition: the single issues it reprints (Metron's issue detail only). */
  collects?: ComicCollects | null;
}

/** The single issues a trade, hardcover or graphic novel reprints. */
export interface ComicCollects {
  metronIds: string[];
  /** "World War Hulk #1–5", or "Incredible Hulk #106–111; World War Hulk #1–5". */
  label: string;
}

const clean = (value: unknown, max: number): string | null => {
  if (typeof value !== "string") return null;
  const trimmed = value.replace(/\s+/g, " ").trim();
  return trimmed ? trimmed.slice(0, max) : null;
};

const id = (value: unknown): string | null =>
  typeof value === "number" && Number.isInteger(value) && value > 0 ? String(value) : null;

const year = (value: unknown): number | null =>
  typeof value === "number" && Number.isInteger(value) && value > 0 && value < 3000 ? value : null;

const https = (value: unknown): string | null =>
  typeof value === "string" && /^https:\/\/[^\s]+$/.test(value) ? value.slice(0, 1000) : null;

/** Where an issue sorts in its series. Numbers below zero and over 9999 don't sort. */
export function issuePosition(number: string | null | undefined): number | null {
  const match = /^\s*#?(\d{1,4}(?:\.\d{1,2})?)/.exec(number ?? "");
  if (!match) return null;
  return Number(match[1]);
}

/** "#12", "Vol. 3" or "TPB": the small label on a comic's cover. Null for prose books. */
export function comicLabel(kind: ComicKind | null | undefined, number: string | null | undefined): string | null {
  if (!kind) return null;
  const n = number?.trim();
  switch (kind) {
    case "issue":
      return n ? `#${n.replace(/^#/, "")}` : "Issue";
    case "collected":
      return n ? `Vol. ${n}` : "TPB";
    case "manga":
      return n ? `Vol. ${n}` : "Manga";
    case "graphic_novel":
      return "GN";
  }
}

/** "Saga (2012)" → "Saga". */
export function seriesTitle(name: string): string {
  return name.replace(/\s*\(\d{4}\)\s*$/, "").trim() || name;
}

/** "Saga 12", "saga #12", "Saga" → the series words and an issue number, if typed. */
export interface ComicName {
  series: string;
  /** Issue number ("12"), without leading zeros. */
  number: string | null;
  /** Volume of a collected edition ("v02" → 2). */
  volume: number | null;
  /** The part after " - ": a story or volume title. */
  subtitle: string | null;
  year: number | null;
}

/**
 * Reads a comic file name, or a pasted one: "Absolute Martian Manhunter v02 - The Agency
 * (2026) (digital) (Son of Ultron-Empire).cbz" → series, volume 2, "The Agency", 2026.
 * Drops the extension, underscores and the bracketed release tags scanners add.
 * Mirrored in ios/Aurora/Domain/Comics.swift (ComicName).
 */
export function parseComicName(raw: string): ComicName {
  let text = raw.replace(/\.(cbz|cbr|cb7|pdf|zip|rar|epub)$/i, "").replace(/_/g, " ");
  let year: number | null = null;
  text = text.replace(/[([{]([^)\]}]*)[)\]}]/g, (_, inner: string) => {
    const y = /^\s*((?:19|20)\d{2})\s*$/.exec(inner);
    if (y && year == null) year = Number(y[1]);
    return " ";
  });
  text = text.replace(/\s+/g, " ").trim();

  let subtitle: string | null = null;
  const dash = text.indexOf(" - ");
  if (dash > 0) {
    const after = text.slice(dash + 3).trim();
    text = text.slice(0, dash).trim();
    if (after && !/^#?\d+$/.test(after)) subtitle = after;
  }

  const vol = /^(.*?)\s+v(?:ol(?:ume)?)?\.?\s*(\d{1,3})(?:\s+#?\s*(\d{1,4}(?:\.\d{1,2})?))?$/i.exec(text);
  if (vol && vol[1].length >= 2) {
    return {
      series: vol[1],
      number: vol[3] ? stripZeros(vol[3]) : null,
      volume: vol[3] ? null : Number(vol[2]),
      subtitle,
      year,
    };
  }
  const issue = /^(.*?)\s*#?\s*(\d{1,4}(?:\.\d{1,2})?)$/.exec(text);
  if (issue && issue[1].length >= 2) {
    return { series: issue[1].replace(/[#\s]+$/, ""), number: stripZeros(issue[2]), volume: null, subtitle, year };
  }
  return { series: text, number: null, volume: null, subtitle, year };
}

function stripZeros(n: string): string {
  return n.replace(/^0+(?=\d)/, "");
}

/** "Saga #12", "Absolute Martian Manhunter Vol. 2: The Agency", or the series. */
export function comicNameTitle(name: ComicName): string {
  if (name.number) return `${name.series} #${name.number}`;
  const base = name.volume != null ? `${name.series} Vol. ${name.volume}` : name.series;
  return name.subtitle ? `${base}: ${name.subtitle}` : base;
}

/** "Saga 12" → series "Saga", issue "12"; a pasted file name works too ("v02" looks up #2). */
export function parseComicQuery(query: string): { series: string; number: string | null } {
  const name = parseComicName(query.replace(/\s+/g, " ").trim());
  return { series: name.series, number: name.number ?? (name.volume != null ? String(name.volume) : null) };
}

/** Metron series types that are books rather than single issues. */
export function kindForSeriesType(type: string | null | undefined): ComicKind {
  const t = (type ?? "").toLowerCase();
  if (t.includes("graphic novel")) return "graphic_novel";
  if (t.includes("trade") || t.includes("hard cover") || t.includes("hardcover") || t.includes("omnibus")) return "collected";
  return "issue";
}

const results = (json: unknown): unknown[] => {
  const list = (json as { results?: unknown })?.results;
  return Array.isArray(list) ? list : [];
};

/** GET /api/series/?name=… */
export function parseMetronSeriesList(json: unknown): ComicSeries[] {
  const out: ComicSeries[] = [];
  for (const raw of results(json)) {
    const s = raw as Record<string, unknown>;
    const metronSeriesId = id(s.id);
    const name = clean(s.series ?? s.name, 300);
    if (!metronSeriesId || !name) continue;
    const seriesType = clean((s.series_type as { name?: unknown } | undefined)?.name, 60);
    out.push({
      metronSeriesId,
      name,
      publisher: clean((s.publisher as { name?: unknown } | undefined)?.name, 120),
      yearBegan: year(s.year_began),
      yearEnd: year(s.year_end),
      issueCount: typeof s.issue_count === "number" && s.issue_count >= 0 ? s.issue_count : null,
      kind: kindForSeriesType(seriesType),
      seriesType,
    });
  }
  return out;
}

/** GET /api/series/{id}/issue_list/ or /api/issue/?series_id=… */
export function parseMetronIssueList(json: unknown, series: Pick<ComicSeries, "name" | "kind" | "metronSeriesId">): ComicIssue[] {
  const out: ComicIssue[] = [];
  for (const raw of results(json)) {
    const issue = parseIssue(raw as Record<string, unknown>, series);
    if (issue) out.push(issue);
  }
  return out.sort((a, b) => (a.position ?? Infinity) - (b.position ?? Infinity) || a.number.localeCompare(b.number));
}

/** GET /api/issue/{id}/: adds page count, writers and ISBN. */
export function parseMetronIssue(json: unknown, kind?: ComicKind): ComicIssue | null {
  const raw = json as Record<string, unknown>;
  const s = (raw?.series ?? {}) as Record<string, unknown>;
  const name = clean(s.name, 300);
  const yearBegan = year(s.year_began);
  const seriesName = name ? (yearBegan && !/\(\d{4}\)$/.test(name) ? `${name} (${yearBegan})` : name) : null;
  if (!seriesName) return null;
  const seriesType = clean((s.series_type as { name?: unknown } | undefined)?.name, 60);
  const issue = parseIssue(raw, { name: seriesName, kind: kind ?? kindForSeriesType(seriesType) });
  if (!issue) return null;
  const page = raw.page;
  issue.pageCount = typeof page === "number" && Number.isInteger(page) && page > 0 && page < 5000 ? page : null;
  const credits = Array.isArray(raw.credits) ? (raw.credits as Record<string, unknown>[]) : [];
  issue.authors = credits
    .filter((c) => Array.isArray(c.role) && (c.role as { name?: unknown }[]).some((r) => /writer|story/i.test(String(r?.name ?? ""))))
    .map((c) => clean(c.creator, 200))
    .filter((name): name is string => !!name)
    .slice(0, 5);
  const isbn = typeof raw.isbn === "string" ? raw.isbn.replace(/[^0-9]/g, "") : "";
  issue.isbn13 = /^97[89]\d{10}$/.test(isbn) ? isbn : null;
  issue.collects = issue.kind === "issue" ? null : parseReprints(raw.reprints);
  return issue;
}

function parseIssue(
  raw: Record<string, unknown>,
  series: Pick<ComicSeries, "name" | "kind"> & { metronSeriesId?: string },
): ComicIssue | null {
  const metronId = id(raw.id);
  const seriesInfo = (raw.series ?? {}) as Record<string, unknown>;
  const metronSeriesId = id(seriesInfo.id) ?? series.metronSeriesId ?? null;
  const number = clean(raw.number, 20);
  if (!metronId || !metronSeriesId || !number) return null;
  const date = typeof raw.store_date === "string" ? raw.store_date : typeof raw.cover_date === "string" ? raw.cover_date : null;
  const published = date && /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : null;
  const label = comicLabel(series.kind, number);
  return {
    metronId,
    metronSeriesId,
    seriesName: series.name,
    number,
    position: issuePosition(number),
    title: `${seriesTitle(series.name)} ${label ?? `#${number}`}`.slice(0, 500),
    coverUrl: https(raw.image),
    publishedYear: published ? Number(published.slice(0, 4)) : null,
    storeDate: published,
    kind: series.kind,
    pageCount: null,
    authors: [],
    isbn13: null,
  };
}

/** The issues to mark read when catching up to `through` (its position or earlier). */
export function issuesThrough(issues: readonly ComicIssue[], through: number): ComicIssue[] {
  return issues.filter((i) => i.position != null && i.position <= through);
}

const searchKey = (text: string): string =>
  text
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9]+/g, " ")
    .replace(/^the /, "")
    .trim();

/** A one-shot: a single special, not a run to read. */
export function isOneShot(series: Pick<ComicSeries, "seriesType" | "issueCount">): boolean {
  return /one[\s-]?shot/i.test(series.seriesType ?? "") || series.issueCount === 1;
}

/**
 * Series in the order a reader is most likely to want them: the run named exactly what they
 * typed first ("World War Hulk (2007)" for "world war hulk"), then names that start with it,
 * then names that only contain it, with one-shots after the runs at each step. Ties keep
 * Metron's order (alphabetical), so the list stays predictable.
 */
export function rankComicSeries<T extends Pick<ComicSeries, "name" | "seriesType" | "issueCount">>(series: readonly T[], query: string): T[] {
  const q = searchKey(query);
  const score = (s: T): number => {
    const title = searchKey(seriesTitle(s.name));
    const match = !q ? 0 : title === q ? 0 : title.startsWith(q) ? 1 : title.includes(q) ? 2 : 3;
    return match * 2 + (isOneShot(s) ? 1 : 0);
  };
  return series
    .map((s, i) => ({ s, i, k: score(s) }))
    .sort((a, b) => a.k - b.k || a.i - b.i)
    .map((x) => x.s);
}

/** What adding a whole series does: mark its issues read, or put them on Want to read. */
export const SERIES_ADD_STATUSES = ["finished", "want_to_read"] as const;
export type SeriesAddStatus = (typeof SERIES_ADD_STATUSES)[number];

/** The sentence a reader sees after adding a series. */
export function seriesAddedMessage(added: number, status: SeriesAddStatus, kind: ComicKind): string {
  const noun = kind === "issue" ? (added === 1 ? "issue" : "issues") : added === 1 ? "volume" : "volumes";
  if (added === 0) return status === "finished" ? "You'd already read all of these." : "These are all in your library already.";
  return status === "finished" ? `Marked ${added} ${noun} read.` : `Added ${added} ${noun} to Want to read.`;
}

/** Metron's `reprints` on a collected edition: [{ id, issue: "World War Hulk (2007) #1" }]. */
export function parseReprints(value: unknown): ComicCollects | null {
  if (!Array.isArray(value)) return null;
  const metronIds: string[] = [];
  const names: string[] = [];
  for (const raw of value.slice(0, 300)) {
    const r = raw as Record<string, unknown>;
    const metronId = id(r?.id);
    const name = clean(r?.issue, 300);
    if (!metronId || !name || metronIds.includes(metronId)) continue;
    metronIds.push(metronId);
    names.push(name);
  }
  if (metronIds.length === 0) return null;
  return { metronIds, label: collectsLabel(names) };
}

/**
 * "World War Hulk (2007) #1" … "#5" → "World War Hulk #1–5". Issues are grouped by series
 * in the order they come, numbers in a row become a range, and past three series the rest
 * are counted ("and 2 more series").
 */
export function collectsLabel(issueNames: readonly string[]): string {
  const groups = new Map<string, string[]>();
  for (const name of issueNames) {
    const match = /^(.*?)\s*(?:Chapter\s*)?#\s*(.+?)\s*$/.exec(name);
    const series = seriesTitle((match ? match[1] : name).trim());
    const list = groups.get(series) ?? [];
    if (match) list.push(match[2]);
    groups.set(series, list);
  }
  const parts = [...groups].map(([series, numbers]) => (numbers.length ? `${series} ${issueRanges(numbers)}` : series));
  const shown = parts.slice(0, 3).join("; ");
  const more = parts.length - 3;
  return (more > 0 ? `${shown} and ${more} more series` : shown).slice(0, 300);
}

/** ["1","2","3","5","Annual 1"] → "#1–3, #5, #Annual 1" (whole numbers in a row join up). */
function issueRanges(numbers: readonly string[]): string {
  const whole = [...new Set(numbers.filter((n) => /^\d{1,4}$/.test(n)).map(Number))].sort((a, b) => a - b);
  const other = [...new Set(numbers.filter((n) => !/^\d{1,4}$/.test(n)))];
  const runs: string[] = [];
  for (let i = 0; i < whole.length; i++) {
    let j = i;
    while (j + 1 < whole.length && whole[j + 1] === whole[j] + 1) j++;
    runs.push(j > i ? `#${whole[i]}–${whole[j]}` : `#${whole[i]}`);
    i = j;
  }
  return [...runs, ...other.map((n) => `#${n}`)].join(", ");
}

/** A trade's single issues, and how many of them the reader has read. */
export interface CollectsProgress {
  label: string;
  total: number;
  read: number;
  /** Where the list came from when it was the Grand Comics Database (its issue id, for the credit link). */
  gcdId?: string | null;
}

/** "You've read all 5 of these as single issues." Null when none are read. */
export function collectsReadLine(read: number, total: number): string | null {
  if (read <= 0 || total <= 0) return null;
  if (read >= total) return total === 1 ? "You've read this one as a single issue." : `You've read all ${total} of these as single issues.`;
  return `You've read ${read} of these ${total} as single issues.`;
}

/** Under a series' name in search: "Image Comics · 2012–2019 · 54 issues". */
export const comicSeriesLine = (s: ComicSeries): string =>
  [
    s.publisher,
    s.yearBegan && (s.yearEnd === s.yearBegan ? `${s.yearBegan}` : `${s.yearBegan}–${s.yearEnd ?? ""}`),
    s.issueCount != null && counted(s.issueCount, s.kind === "issue" ? "issue" : "volume"),
  ]
    .filter(Boolean)
    .join(" · ");

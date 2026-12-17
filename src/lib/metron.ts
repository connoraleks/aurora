import "server-only";

import {
  parseComicQuery,
  parseMetronIssue,
  parseMetronIssueList,
  parseMetronSeriesList,
  rankComicSeries,
  type ComicIssue,
  type ComicKind,
  type ComicSeries,
} from "@/domain/comics";
import { catalogUserAgent } from "@/lib/open-library";

/**
 * Metron (https://metron.cloud), the open comic database, for single issues and their
 * series. Needs a free metron.cloud account: METRON_USERNAME + METRON_PASSWORD, or an API
 * token from https://metron.cloud/accounts/tokens/ in METRON_API_TOKEN (Metron takes either).
 * Metron allows 20 requests a minute and 5,000 a day per account, shared by every reader,
 * so identical requests are cached for a day and each issue is saved in our own books
 * table the first time someone adds it.
 */

const BASE = "https://metron.cloud/api";
const TIMEOUT_MS = 8000;

export class MetronError extends Error {
  constructor(
    message: string,
    readonly kind: "not_configured" | "rate_limited" | "failed",
  ) {
    super(message);
  }
}

/** The Authorization header for Metron: an API token, else the account's username and password. */
function authorization(): string | null {
  const token = process.env.METRON_API_TOKEN?.trim();
  if (token) return `Bearer ${token}`;
  const user = process.env.METRON_USERNAME?.trim();
  const password = process.env.METRON_PASSWORD;
  if (user && password) return `Basic ${Buffer.from(`${user}:${password}`).toString("base64")}`;
  return null;
}

export function metronConfigured(): boolean {
  return authorization() != null;
}

async function getJson(path: string): Promise<unknown> {
  const auth = authorization();
  if (!auth) throw new MetronError("Comic search isn't set up yet.", "not_configured");
  let res: Response;
  try {
    res = await fetch(`${BASE}${path}`, {
      signal: AbortSignal.timeout(TIMEOUT_MS),
      headers: { Accept: "application/json", Authorization: auth, "User-Agent": catalogUserAgent() },
      next: { revalidate: 86_400 },
    });
  } catch {
    throw new MetronError("Comic search isn't responding.", "failed");
  }
  if (res.status === 429) throw new MetronError("Comic search is busy. Try again in a minute.", "rate_limited");
  if (!res.ok) throw new MetronError(`Comic search responded ${res.status}.`, "failed");
  return res.json();
}

/** Series matching the typed words, plus the typed issue in the top few series ("Saga 12"). */
export async function searchComics(query: string): Promise<{ series: ComicSeries[]; issues: ComicIssue[] }> {
  const { series: words, number } = parseComicQuery(query.slice(0, 200));
  if (words.length < 2) return { series: [], issues: [] };
  // Metron answers alphabetically; put the run they named first, one-shots after runs.
  const series = rankComicSeries(parseMetronSeriesList(await getJson(`/series/?${new URLSearchParams({ name: words })}`)), words).slice(0, 20);
  if (!number) return { series, issues: [] };
  const issues = (
    await Promise.all(
      series.slice(0, 3).map(async (s) => {
        try {
          const json = await getJson(`/issue/?${new URLSearchParams({ series_id: s.metronSeriesId, number })}`);
          return parseMetronIssueList(json, s);
        } catch {
          return [];
        }
      }),
    )
  ).flat();
  return { series, issues };
}

/** A page of a series' issues (Metron pages its lists), in reading order. */
export async function seriesIssues(
  series: Pick<ComicSeries, "metronSeriesId" | "name" | "kind">,
  page = 1,
): Promise<{ issues: ComicIssue[]; hasMore: boolean }> {
  const json = await getJson(`/series/${series.metronSeriesId}/issue_list/?page=${page}`);
  return { issues: parseMetronIssueList(json, series), hasMore: !!(json as { next?: unknown })?.next };
}

/** Every issue of a series up to a few pages (for catching up on a run). */
export async function allSeriesIssues(series: Pick<ComicSeries, "metronSeriesId" | "name" | "kind">, maxPages = 5) {
  const out: ComicIssue[] = [];
  for (let page = 1; page <= maxPages; page++) {
    const { issues, hasMore } = await seriesIssues(series, page);
    out.push(...issues);
    if (!hasMore) break;
  }
  return out;
}

/** One issue with its page count, writers and ISBN. */
export async function comicIssue(metronId: string, kind?: ComicKind): Promise<ComicIssue | null> {
  if (!/^\d{1,12}$/.test(metronId)) return null;
  return parseMetronIssue(await getJson(`/issue/${metronId}/`), kind);
}

/** One series' details (its name and kind), for links that carry only the id. */
export async function comicSeries(metronSeriesId: string): Promise<ComicSeries | null> {
  if (!/^\d{1,12}$/.test(metronSeriesId)) return null;
  const json = (await getJson(`/series/${metronSeriesId}/`)) as Record<string, unknown>;
  const [series] = parseMetronSeriesList({
    results: [{ ...json, series: json.name && json.year_began ? `${json.name} (${json.year_began})` : json.name }],
  });
  return series ?? null;
}

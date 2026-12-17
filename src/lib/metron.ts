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
import { sameIssueNumber } from "@/domain/gcd";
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

/**
 * Metron's ids for issues the Grand Comics Database lists (a trade's reprinted issues).
 * Metron records each issue's GCD id, so per series: find one issue by its GCD id, read its
 * series, then match the rest by number in that series' issue list (3 or 4 requests for a
 * whole run instead of one per issue). Issues Metron doesn't know are left out. Throws when
 * Metron can't be reached, so the caller can try again later; null when it isn't set up.
 */
export async function metronIdsForGcdIssues(
  origins: readonly { gcdId: string; seriesName: string; number: string | null }[],
): Promise<string[] | null> {
  if (!metronConfigured()) return null;
  const byGcd = async (gcdId: string): Promise<string | null> => {
    const [first] = (((await getJson(`/issue/?${new URLSearchParams({ gcd_id: gcdId })}`)) as { results?: { id?: unknown }[] })?.results ?? []);
    const found = typeof first?.id === "number" || typeof first?.id === "string" ? String(first.id) : null;
    return found && /^\d{1,12}$/.test(found) ? found : null;
  };

  const groups = new Map<string, typeof origins[number][]>();
  for (const o of origins) groups.set(o.seriesName, [...(groups.get(o.seriesName) ?? []), o]);

  const found = new Map<string, string>();
  for (const group of [...groups.values()].slice(0, 6)) {
    // One issue of the run, found by its GCD id (a second try if Metron lacks the first).
    let anchor: string | null = null;
    for (const o of group.slice(0, 2)) {
      anchor = await byGcd(o.gcdId);
      if (anchor) {
        found.set(o.gcdId, anchor);
        break;
      }
    }
    if (!anchor) continue;
    const issue = parseMetronIssue(await getJson(`/issue/${anchor}/`));
    if (!issue) continue;
    const run = await allSeriesIssues({ metronSeriesId: issue.metronSeriesId, name: issue.seriesName, kind: issue.kind }, 3);
    let lookups = 0;
    for (const o of group) {
      if (found.has(o.gcdId)) continue;
      const match = o.number ? run.find((i) => sameIssueNumber(i.number, o.number!)) : undefined;
      if (match) found.set(o.gcdId, match.metronId);
      else if (lookups++ < 4) {
        const id = await byGcd(o.gcdId);
        if (id) found.set(o.gcdId, id);
      }
    }
  }
  return [...new Set(origins.flatMap((o) => (found.has(o.gcdId) ? [found.get(o.gcdId)!] : [])))];
}

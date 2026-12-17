/**
 * The Grand Comics Database (comics.org): reading its API's answers, for linking a trade
 * found by ISBN to the single issues it reprints. Pure functions; the requests are in
 * src/lib/gcd.ts.
 */

/** The forms of one ISBN the database might hold (it stores ISBNs as printed). */
export interface IsbnForms {
  isbn13: string;
  isbn13h: string | null;
  isbn10h: string | null;
}

/**
 * The lookups to try, most likely first: GCD's issue filter matches its ISBN field exactly,
 * and indexers type the ISBN as printed ("978-0-7851-3123-6", sometimes with the ISBN-10
 * after a semicolon). The barcode field holds digits only.
 */
export function isbnLookups(forms: IsbnForms): { field: "isbn" | "barcode"; value: string }[] {
  const { isbn13, isbn13h, isbn10h } = forms;
  const values = [
    isbn13h,
    isbn13,
    isbn13h && isbn10h ? `${isbn13h}; ${isbn10h}` : null,
    isbn13h && isbn10h ? `${isbn10h}; ${isbn13h}` : null,
    isbn10h,
  ].filter((v): v is string => !!v);
  const lookups: { field: "isbn" | "barcode"; value: string }[] = [...new Set(values)].map((value) => ({ field: "isbn", value }));
  return [...lookups, { field: "barcode", value: isbn13 }];
}

const results = (json: unknown): Record<string, unknown>[] => {
  const list = (json as { results?: unknown })?.results;
  return Array.isArray(list) ? list.filter((r): r is Record<string, unknown> => !!r && typeof r === "object") : [];
};

const gcdId = (value: unknown): string | null => {
  const s = typeof value === "number" && Number.isInteger(value) ? String(value) : typeof value === "string" ? value : "";
  return /^\d{1,12}$/.test(s) ? s : null;
};

const clean = (value: unknown, max: number): string | null => {
  if (typeof value !== "string") return null;
  const s = value.replace(/\s+/g, " ").trim();
  return s ? s.slice(0, max) : null;
};

/** The issue a trade's ISBN found: the main edition rather than a variant cover. */
export function pickGcdIssue(json: unknown): string | null {
  const found = results(json);
  const main = found.find((r) => r.variant_of == null) ?? found[0];
  return main ? gcdId(main.id) : null;
}

/**
 * An issue's number from GCD's descriptor: "5" → "5", "v2#3" → "3", "1 - The Fall" → "1".
 * "[nn]" (no number) and one-shots come back empty.
 */
export function gcdIssueNumber(descriptor: unknown): string | null {
  let s = clean(descriptor, 80);
  if (!s) return null;
  s = s.replace(/\s+-\s+.*$/, "");
  const hash = s.lastIndexOf("#");
  if (hash >= 0) s = s.slice(hash + 1);
  s = s.trim();
  if (!s || /^\[?nn\]?$/i.test(s)) return null;
  return s.slice(0, 20);
}

export interface GcdOrigin {
  gcdId: string;
  seriesName: string;
  number: string | null;
}

/**
 * GET /reprints/?target_issue={trade}: the issues the trade reprints, once each, in the
 * order the database lists them (one row per story, so an issue shows up several times).
 */
export function parseGcdReprintOrigins(json: unknown, tradeGcdId: string): GcdOrigin[] {
  const seen = new Set<string>();
  const out: GcdOrigin[] = [];
  for (const row of results(json)) {
    const origin = (row.origin_issue ?? null) as Record<string, unknown> | null;
    const id = gcdId(origin?.id);
    const seriesName = clean(origin?.series_name, 200);
    if (!id || !seriesName || id === tradeGcdId || seen.has(id)) continue;
    seen.add(id);
    out.push({ gcdId: id, seriesName, number: gcdIssueNumber(origin?.descriptor) });
  }
  return out;
}

/** "World War Hulk #3" for the collects line (the series alone when it has no number). */
export function gcdOriginName(origin: GcdOrigin): string {
  return origin.number ? `${origin.seriesName} #${origin.number}` : origin.seriesName;
}

/** Issue numbers compared across databases: "001" = "1", "1.MU" stays itself, case ignored. */
export function sameIssueNumber(a: string, b: string): boolean {
  const norm = (n: string) => n.trim().toLowerCase().replace(/^0+(?=\d)/, "");
  return norm(a) === norm(b);
}

/** The database's page for an issue, for the credit link. */
export const gcdIssueUrl = (id: string) => `https://www.comics.org/issue/${id}/`;

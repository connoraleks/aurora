import "server-only";

import * as ISBN from "isbn3";
import { isbnLookups, parseGcdReprintOrigins, pickGcdIssue, type GcdOrigin } from "@/domain/gcd";
import { catalogUserAgent } from "@/lib/open-library";

/**
 * The Grand Comics Database's API (https://www.comics.org/api/v2/), for linking a trade
 * found by ISBN to the issues it reprints. Its data is CC BY-SA 4.0: the book page credits
 * it with a link. Signed in (GCD_USERNAME + GCD_PASSWORD, or GCD_API_TOKEN from
 * /api/v2/auth/token/) it allows 2,000 requests a day; without an account, 30 an hour per
 * server address, which is enough for a trickle but not a backlog.
 */

const BASE = "https://www.comics.org/api/v2";
const TIMEOUT_MS = 8000;
/** After "slow down", leave the database alone for a while. */
const COOL_OFF_MS = 15 * 60_000;
let coolOffUntil = 0;

export class GcdError extends Error {
  constructor(
    message: string,
    readonly kind: "rate_limited" | "failed",
  ) {
    super(message);
  }
}

function authorization(): string | null {
  const token = process.env.GCD_API_TOKEN?.trim();
  if (token) return `Token ${token}`;
  const user = process.env.GCD_USERNAME?.trim();
  const password = process.env.GCD_PASSWORD;
  if (user && password) return `Basic ${Buffer.from(`${user}:${password}`).toString("base64")}`;
  return null;
}

/** Signed in to the database (2,000 requests a day rather than 30 an hour). */
export const gcdSignedIn = () => authorization() != null;

async function getJson(path: string): Promise<unknown> {
  if (Date.now() < coolOffUntil) throw new GcdError("The Grand Comics Database asked us to slow down.", "rate_limited");
  const auth = authorization();
  let res: Response;
  try {
    res = await fetch(`${BASE}${path}`, {
      signal: AbortSignal.timeout(TIMEOUT_MS),
      headers: { Accept: "application/json", "User-Agent": catalogUserAgent(), ...(auth ? { Authorization: auth } : {}) },
      next: { revalidate: 86_400 },
    });
  } catch {
    throw new GcdError("The Grand Comics Database isn't responding.", "failed");
  }
  if (res.status === 429) {
    coolOffUntil = Date.now() + COOL_OFF_MS;
    throw new GcdError("The Grand Comics Database asked us to slow down.", "rate_limited");
  }
  if (!res.ok) throw new GcdError(`The Grand Comics Database responded ${res.status}.`, "failed");
  return res.json();
}

/** The database's issue id for a printed ISBN-13, or null when it doesn't have the book. */
export async function gcdIssueForIsbn(isbn13: string): Promise<string | null> {
  const parsed = ISBN.parse(isbn13);
  if (!parsed?.isValid) return null;
  const forms = {
    isbn13: parsed.isbn13,
    isbn13h: parsed.isbn13h ?? null,
    isbn10h: parsed.isbn10h ?? null,
  };
  for (const isbn of isbnLookups(forms)) {
    const id = pickGcdIssue(await getJson(`/issues/?${new URLSearchParams({ isbn, page_size: "5" })}`));
    if (id) return id;
  }
  return null;
}

/** The issues a trade reprints (first 200 stories' worth: plenty for any omnibus we'd show). */
export async function gcdReprintOrigins(tradeGcdId: string): Promise<GcdOrigin[]> {
  if (!/^\d{1,12}$/.test(tradeGcdId)) return [];
  return parseGcdReprintOrigins(
    await getJson(`/reprints/?${new URLSearchParams({ target_issue: tradeGcdId, page_size: "200" })}`),
    tradeGcdId,
  );
}

import "server-only";

import { createSign } from "node:crypto";

/**
 * App Store Connect API calls from the website's background jobs (Discord posts, TestFlight
 * feedback copy). The API key lives in the database (app.config store_updates_asc_*), handed
 * over from the repository's secrets; see docs/app-store-updates.md.
 */

export const ASC = "https://api.appstoreconnect.apple.com";

export interface AscKey {
  keyId: string;
  issuerId: string;
  privateKey: string;
}

export interface AscItem {
  id: string;
  type: string;
  attributes?: Record<string, unknown>;
  relationships?: Record<string, { data?: { id?: string } }>;
}

export interface AscPage {
  data?: AscItem[];
  included?: AscItem[];
  links?: { next?: string };
}

const b64url = (input: string | Buffer) =>
  Buffer.from(input).toString("base64").replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");

/** App Store Connect wants a short-lived ES256 JWT signed with the API key. */
export function ascToken({ keyId, issuerId, privateKey }: AscKey) {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" }));
  const now = Math.floor(Date.now() / 1000);
  const payload = b64url(JSON.stringify({ iss: issuerId, iat: now, exp: now + 10 * 60, aud: "appstoreconnect-v1" }));
  const key = privateKey.includes("BEGIN") ? privateKey : Buffer.from(privateKey, "base64").toString("utf8");
  const signer = createSign("SHA256");
  signer.update(`${header}.${payload}`);
  return `${header}.${payload}.${b64url(signer.sign({ key, dsaEncoding: "ieee-p1363" }))}`;
}

/** A client for one job run: `get` fetches a path (or a full `links.next` URL). */
export function ascClient(key: AscKey) {
  const token = ascToken(key);
  const get = async (pathOrUrl: string): Promise<AscPage> => {
    const url = pathOrUrl.startsWith("https://") ? pathOrUrl : `${ASC}${pathOrUrl}`;
    if (!url.startsWith(`${ASC}/`)) throw new Error("App Store Connect: unexpected URL");
    const res = await fetch(url, {
      headers: { Authorization: `Bearer ${token}` },
      cache: "no-store",
      signal: AbortSignal.timeout(15_000),
    });
    if (!res.ok) throw new Error(`App Store Connect ${new URL(url).pathname}: HTTP ${res.status}`);
    return (await res.json()) as AscPage;
  };
  /** Every page of a list (up to `maxPages`). */
  const all = async (path: string, maxPages = 10) => {
    const items: AscItem[] = [];
    let next: string | undefined = path;
    for (let page = 0; next && page < maxPages; page += 1) {
      const json = await get(next);
      items.push(...(json.data ?? []));
      next = json.links?.next;
    }
    return items;
  };
  return { get, all };
}

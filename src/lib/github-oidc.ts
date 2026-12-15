import "server-only";

import { createPublicKey, verify, type JsonWebKey } from "node:crypto";

/**
 * Proof that a request comes from one of this repository's own GitHub Actions workflows, run on
 * main. GitHub signs a short-lived token (OIDC) for a workflow that asks for one; we check the
 * signature against GitHub's published keys and then who it was issued to.
 *
 * Used once, to hand the Discord webhook and App Store Connect key from the repository's
 * secrets to the website without anyone copying them by hand
 * (.github/workflows/store-updates-secrets.yml → /api/v1/store-updates/secrets).
 */

export const GITHUB_ISSUER = "https://token.actions.githubusercontent.com";
export const OIDC_AUDIENCE = "https://bookworms.live";
export const REPOSITORY = "connoraleks/aurora";

interface Claims {
  iss?: string;
  aud?: string | string[];
  exp?: number;
  nbf?: number;
  repository?: string;
  ref?: string;
  workflow_ref?: string;
}

const fromB64url = (text: string) => Buffer.from(text.replace(/-/g, "+").replace(/_/g, "/"), "base64");

let keys: { at: number; byKid: Map<string, JsonWebKey> } | null = null;

async function githubKey(kid: string): Promise<JsonWebKey | undefined> {
  if (!keys || Date.now() - keys.at > 60 * 60 * 1000 || !keys.byKid.has(kid)) {
    const res = await fetch(`${GITHUB_ISSUER}/.well-known/jwks`, { cache: "no-store", signal: AbortSignal.timeout(10_000) });
    if (!res.ok) throw new Error(`GitHub keys: HTTP ${res.status}`);
    const { keys: list } = (await res.json()) as { keys: (JsonWebKey & { kid: string })[] };
    keys = { at: Date.now(), byKid: new Map(list.map((k) => [k.kid, k])) };
  }
  return keys.byKid.get(kid);
}

/**
 * True when `token` is a valid GitHub Actions token for `workflowFile` in this repository, run
 * on main. `now` (seconds) is for tests.
 */
export async function isOurWorkflow(token: string, workflowFile: string, now = Date.now() / 1000): Promise<boolean> {
  const parts = token.split(".");
  if (parts.length !== 3) return false;
  let header: { alg?: string; kid?: string };
  let claims: Claims;
  try {
    header = JSON.parse(fromB64url(parts[0]).toString("utf8"));
    claims = JSON.parse(fromB64url(parts[1]).toString("utf8"));
  } catch {
    return false;
  }
  if (header.alg !== "RS256" || !header.kid) return false;

  const jwk = await githubKey(header.kid);
  if (!jwk) return false;
  const signed = verify("RSA-SHA256", Buffer.from(`${parts[0]}.${parts[1]}`), createPublicKey({ key: jwk, format: "jwk" }), fromB64url(parts[2]));
  if (!signed) return false;

  const audiences = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  return (
    claims.iss === GITHUB_ISSUER &&
    audiences.includes(OIDC_AUDIENCE) &&
    typeof claims.exp === "number" &&
    claims.exp > now &&
    (claims.nbf === undefined || claims.nbf <= now + 60) &&
    claims.repository === REPOSITORY &&
    claims.ref === "refs/heads/main" &&
    claims.workflow_ref === `${REPOSITORY}/.github/workflows/${workflowFile}@refs/heads/main`
  );
}

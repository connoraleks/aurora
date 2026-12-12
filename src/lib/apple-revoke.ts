import "server-only";

import { createPrivateKey, sign } from "node:crypto";

/**
 * Sign in with Apple token revocation, which Apple asks for when someone deletes their account
 * (https://developer.apple.com/documentation/sign_in_with_apple/revoke_tokens).
 *
 * The iPhone app asks Apple for a fresh authorization code just before deleting, sends it here,
 * and we swap it for a refresh token and revoke that. Revoking removes Book Worms from the
 * person's Apple ID ("Sign in with Apple" apps list), so a later sign-up starts fresh.
 *
 * Needs APPLE_SIGN_IN_PRIVATE_KEY: the contents of the Sign in with Apple .p8 key (the same key
 * behind the Supabase Apple client secret). Team and key id default to Book Worms' own.
 */

const APPLE = "https://appleid.apple.com";
const NATIVE_CLIENT_ID = "com.connoraleks.aurora";

export type RevokeResult = "revoked" | "not_configured" | "failed";

function config() {
  const raw = process.env.APPLE_SIGN_IN_PRIVATE_KEY?.trim();
  if (!raw) return null;
  // Vercel keeps newlines, but a pasted one-liner with literal \n is common too.
  const pem = raw.includes("\\n") ? raw.replaceAll("\\n", "\n") : raw;
  return {
    pem,
    teamId: process.env.APPLE_TEAM_ID?.trim() || "Y2Y36HTY46",
    keyId: process.env.APPLE_SIGN_IN_KEY_ID?.trim() || "6PTLXXB9Y9",
  };
}

const b64url = (input: Buffer | string) => Buffer.from(input).toString("base64url");

/** The short-lived ES256 client secret Apple's token endpoints want. Exported for tests. */
export function appleClientSecret(opts: { pem: string; teamId: string; keyId: string; clientId: string; now?: number }): string {
  const iat = Math.floor((opts.now ?? Date.now()) / 1000);
  const header = b64url(JSON.stringify({ alg: "ES256", kid: opts.keyId }));
  const payload = b64url(JSON.stringify({ iss: opts.teamId, iat, exp: iat + 300, aud: APPLE, sub: opts.clientId }));
  const signature = sign("sha256", Buffer.from(`${header}.${payload}`), {
    key: createPrivateKey(opts.pem),
    dsaEncoding: "ieee-p1363",
  });
  return `${header}.${payload}.${b64url(signature)}`;
}

export async function revokeAppleAuthorization(authorizationCode: string, clientId = NATIVE_CLIENT_ID): Promise<RevokeResult> {
  const cfg = config();
  if (!cfg) return "not_configured";

  try {
    const secret = appleClientSecret({ ...cfg, clientId });
    const tokenRes = await fetch(`${APPLE}/auth/token`, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ client_id: clientId, client_secret: secret, code: authorizationCode, grant_type: "authorization_code" }),
      signal: AbortSignal.timeout(8000),
    });
    if (!tokenRes.ok) {
      console.error("apple token exchange failed", tokenRes.status, await tokenRes.text().catch(() => ""));
      return "failed";
    }
    const tokens = (await tokenRes.json()) as { refresh_token?: string; access_token?: string };
    const token = tokens.refresh_token ?? tokens.access_token;
    if (!token) return "failed";

    const revokeRes = await fetch(`${APPLE}/auth/revoke`, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: clientId,
        client_secret: secret,
        token,
        token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token",
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!revokeRes.ok) {
      console.error("apple revoke failed", revokeRes.status);
      return "failed";
    }
    return "revoked";
  } catch (error) {
    console.error("apple revoke error", error);
    return "failed";
  }
}

import "server-only";

import { createHash, sign } from "node:crypto";
import type { PushResult } from "./apns";

/**
 * Firebase Cloud Messaging, which brings alerts to Android. A phone is named by its Firebase
 * installation id, and gets only data: the app shows the alert itself, so that one for
 * somebody who isn't signed in on that phone anymore is never seen.
 *
 * Env: FIREBASE_SERVICE_ACCOUNT, the contents of a service account's key file (JSON).
 */

export interface FcmConfig {
  project: string;
  email: string;
  pem: string;
}

export function fcmConfig(): FcmConfig | null {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT?.trim();
  if (!raw) return null;
  try {
    const { project_id: project, client_email: email, private_key: pem } = JSON.parse(raw) as Record<string, unknown>;
    if (typeof project === "string" && typeof email === "string" && typeof pem === "string") return { project, email, pem };
  } catch {
    // Said below, without a word of what it holds.
  }
  console.error("FIREBASE_SERVICE_ACCOUNT isn't a service account's key file");
  return null;
}

export interface AndroidPush {
  fid: string;
  data: Record<string, string>;
}

const SIGN_IN = "https://oauth2.googleapis.com/token";
const SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const AT_ONCE = 50;
/** Google takes 4,096 bytes of data. */
const MOST_BYTES = 3_800;
/** As long as the database still offers a notification to be sent. */
const KEPT_FOR = "172800s";

const access = new Map<string, { token: string; until: number }>();

/** What Google lets this account send with, for an hour. Null when it can't be had now. */
async function accessToken(cfg: FcmConfig): Promise<string | null> {
  const known = access.get(cfg.email);
  if (known && Date.now() <= known.until) return known.token;
  try {
    const now = Math.floor(Date.now() / 1000);
    const part = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
    const claim = `${part({ alg: "RS256", typ: "JWT" })}.${part({ iss: cfg.email, scope: SCOPE, aud: SIGN_IN, iat: now, exp: now + 3600 })}`;
    const assertion = `${claim}.${sign("sha256", Buffer.from(claim), cfg.pem).toString("base64url")}`;
    const response = await fetch(SIGN_IN, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }).toString(),
      signal: AbortSignal.timeout(10_000),
    });
    const answer = (await response.json()) as { access_token?: string; expires_in?: number };
    if (response.ok && answer.access_token) {
      access.set(cfg.email, { token: answer.access_token, until: Date.now() + ((answer.expires_in ?? 3600) - 300) * 1000 });
      return answer.access_token;
    }
    console.error("fcm: couldn't sign in", response.status);
  } catch (error) {
    console.error("fcm: couldn't sign in", (error as Error).name);
  }
  return null;
}

interface Detail {
  errorCode?: string;
  fieldViolations?: { field?: string }[];
}

/** What became of one, by Google's answer. Status 0: there was none. */
export function fcmResult(status: number, body: string): PushResult {
  if (status === 200) return "sent";
  let details: Detail[] = [];
  try {
    const said = (JSON.parse(body) as { error?: { details?: unknown } } | null)?.error?.details;
    if (Array.isArray(said)) details = said as Detail[];
  } catch {
    // Not from the sender itself: only the status counts.
  }
  const code = details.find((one) => one.errorCode)?.errorCode;
  const noPhone = details.some((one) => one.fieldViolations?.some((wrong) => wrong.field === "message.fid"));
  if (code === "UNREGISTERED" || code === "SENDER_ID_MISMATCH" || noPhone) return "gone";
  // Without one of those, 401, 403 and 404 are about our key or project, not about the message.
  return [0, 401, 403, 404, 429].includes(status) || status >= 500 ? "failed" : "rejected";
}

/** Sends each, and says what became of it, in the order given. */
export async function sendAndroid(cfg: FcmConfig, messages: AndroidPush[]): Promise<PushResult[]> {
  if (messages.length === 0) return [];
  const token = await accessToken(cfg);
  if (!token) return messages.map(() => "failed");

  const one = async ({ fid, data }: AndroidPush): Promise<PushResult> => {
    let status = 0;
    let body = "";
    try {
      const response = await fetch(`https://fcm.googleapis.com/v1/projects/${cfg.project}/messages:send`, {
        method: "POST",
        headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        // High: each is shown at once, which is what wakes a sleeping phone for it.
        body: JSON.stringify({ message: { fid, data: fitted(data), android: { priority: "HIGH", ttl: KEPT_FOR } } }),
        signal: AbortSignal.timeout(10_000),
      });
      status = response.status;
      body = await response.text();
    } catch {
      status = 0;
    }
    if (status === 401) access.delete(cfg.email);
    const result = fcmResult(status, body);
    if (result === "failed" || result === "rejected") console.error("fcm didn't take a push", status);
    return result;
  };

  const results = new Array<PushResult>(messages.length);
  let next = 0;
  const line = async () => {
    for (let i = next++; i < messages.length; i = next++) results[i] = await one(messages[i]);
  };
  await Promise.all(Array.from({ length: Math.min(AT_ONCE, messages.length) }, line));
  return results;
}

/** As it's sent, where a quote or a new line is two letters. */
const bytes = (words: string) => Buffer.byteLength(JSON.stringify(words)) - 2;

/** As much of it as Google takes: the text is cut first, then the title, between letters. */
export function fitted(data: Record<string, string>): Record<string, string> {
  const cut = { ...data };
  for (const part of ["body", "title"]) {
    const over = Buffer.byteLength(JSON.stringify(cut)) - MOST_BYTES;
    if (over <= 0 || cut[part] === undefined) continue;
    let room = bytes(cut[part]) - over - bytes("…");
    let kept = "";
    for (const { segment } of new Intl.Segmenter("en", { granularity: "grapheme" }).segment(cut[part])) {
      room -= bytes(segment);
      if (room < 0) break;
      kept += segment;
    }
    if (kept) cut[part] = `${kept}…`;
    else delete cut[part];
  }
  return cut;
}

/** Tells the app whose an alert is without naming them to Google: it makes the same of who is signed in. */
export function readerMark(userId: string, fid: string): string {
  return createHash("sha256").update(`${userId}:${fid}`).digest("hex").slice(0, 16);
}

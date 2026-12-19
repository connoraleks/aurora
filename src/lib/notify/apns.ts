import "server-only";

import { connect, type ClientHttp2Session } from "node:http2";
import { createPrivateKey, sign } from "node:crypto";

/**
 * Apple Push Notification service, token-based (a .p8 key with APNs enabled).
 * APNs only speaks HTTP/2, which fetch doesn't, so this uses node:http2 directly.
 *
 * Env: APNS_PRIVATE_KEY (the .p8 file's contents), APNS_KEY_ID. Team and bundle id default
 * to Book Worms' own (APPLE_TEAM_ID, APNS_TOPIC).
 */

export interface ApnsConfig {
  pem: string;
  keyId: string;
  teamId: string;
  topic: string;
}

export function apnsConfig(): ApnsConfig | null {
  const raw = process.env.APNS_PRIVATE_KEY?.trim();
  const keyId = process.env.APNS_KEY_ID?.trim();
  if (!raw || !keyId) return null;
  return {
    pem: raw.includes("\\n") ? raw.replaceAll("\\n", "\n") : raw,
    keyId,
    teamId: process.env.APPLE_TEAM_ID?.trim() || "Y2Y36HTY46",
    topic: process.env.APNS_TOPIC?.trim() || "com.connoraleks.aurora",
  };
}

const b64url = (input: Buffer | string) => Buffer.from(input).toString("base64url");

/** The provider token APNs wants (valid up to an hour). Exported for tests. */
export function apnsJwt(cfg: Pick<ApnsConfig, "pem" | "keyId" | "teamId">, now = Date.now()): string {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: cfg.keyId }));
  const payload = b64url(JSON.stringify({ iss: cfg.teamId, iat: Math.floor(now / 1000) }));
  const signature = sign("sha256", Buffer.from(`${header}.${payload}`), { key: createPrivateKey(cfg.pem), dsaEncoding: "ieee-p1363" });
  return `${header}.${payload}.${b64url(signature)}`;
}

export interface PushMessage {
  token: string;
  environment: "sandbox" | "production";
  title: string;
  body: string | null;
  badge: number;
  /** Groups notifications in Notification Center (a discussion, a club). */
  threadId?: string;
  /** Extra keys for the app: where to go when tapped. */
  data: Record<string, string>;
}

/**
 * "gone": the phone no longer takes our pushes (its token is removed). "failed": may work
 * later (APNs down, busy, slow, or our key refused), so it is tried again. "rejected": APNs
 * will never take this message, so it isn't.
 */
export type PushResult = "sent" | "gone" | "failed" | "rejected";

const HOSTS = { production: "https://api.push.apple.com", sandbox: "https://api.sandbox.push.apple.com" } as const;

/**
 * Our key isn't valid for the environment this phone is on: a key made for Production only
 * can't reach builds installed from Xcode (sandbox). Trying again can't help until the key
 * itself changes.
 */
const WRONG_ENVIRONMENT = "BadEnvironmentKeyInToken";

/** Whether a refused push is worth another try: nothing came back, APNs is busy or down, or our key was refused. */
export function pushFailure(status: number, reason?: string): Extract<PushResult, "failed" | "rejected"> {
  if (reason === WRONG_ENVIRONMENT) return "rejected";
  return status === 0 || status === 403 || status === 429 || status >= 500 ? "failed" : "rejected";
}

/**
 * Sends a batch over one HTTP/2 connection per environment. Returns a result per message, in
 * the order given (one phone can be sent several notifications in a batch).
 */
export async function sendPushes(cfg: ApnsConfig, messages: PushMessage[]): Promise<PushResult[]> {
  if (messages.length === 0) return [];
  const jwt = apnsJwt(cfg);
  const sessions = new Map<string, ClientHttp2Session>();

  const session = (env: PushMessage["environment"]) => {
    let s = sessions.get(env);
    if (!s) {
      s = connect(HOSTS[env]);
      s.on("error", (err) => console.error("apns session error", err.message));
      sessions.set(env, s);
    }
    return s;
  };

  const one = (m: PushMessage) =>
    new Promise<PushResult>((resolve) => {
      const payload = JSON.stringify({
        aps: {
          alert: m.body ? { title: m.title, body: m.body } : { title: m.title },
          badge: m.badge,
          sound: "default",
          ...(m.threadId ? { "thread-id": m.threadId } : {}),
        },
        ...m.data,
      });
      let req;
      try {
        req = session(m.environment).request({
          ":method": "POST",
          ":path": `/3/device/${m.token}`,
          authorization: `bearer ${jwt}`,
          "apns-topic": cfg.topic,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        });
      } catch (err) {
        console.error("apns request failed", (err as Error).message);
        resolve("failed");
        return;
      }
      let status = 0;
      let body = "";
      req.setTimeout(10_000, () => {
        req.close();
        resolve("failed");
      });
      req.on("response", (headers) => {
        status = Number(headers[":status"]);
      });
      req.setEncoding("utf8");
      req.on("data", (chunk: string) => (body += chunk));
      req.on("end", () => {
        if (status === 200) return resolve("sent");
        // 410 Unregistered, or a token from the other environment / another app.
        let reason: string | undefined;
        try {
          reason = body ? (JSON.parse(body) as { reason?: string }).reason : undefined;
        } catch {
          reason = undefined;
        }
        if (status === 410 || reason === "BadDeviceToken" || reason === "Unregistered" || reason === "DeviceTokenNotForTopic") {
          return resolve("gone");
        }
        // Expected for dev builds while the key is Production-only, so not an error.
        if (reason === WRONG_ENVIRONMENT) console.warn(`apns: the push key doesn't cover ${m.environment}, so this build gets no pushes`);
        else console.error("apns rejected", status, reason);
        resolve(pushFailure(status, reason));
      });
      req.on("error", () => resolve("failed"));
      req.end(payload);
    });

  try {
    return await Promise.all(messages.map(one));
  } finally {
    for (const s of sessions.values()) s.close();
  }
}

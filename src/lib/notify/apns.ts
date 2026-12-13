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

export type PushResult = "sent" | "gone" | "failed";

const HOSTS = { production: "https://api.push.apple.com", sandbox: "https://api.sandbox.push.apple.com" } as const;

/** Sends a batch over one HTTP/2 connection per environment. Returns a result per token. */
export async function sendPushes(cfg: ApnsConfig, messages: PushMessage[]): Promise<Map<string, PushResult>> {
  const results = new Map<string, PushResult>();
  if (messages.length === 0) return results;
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
        const reason = body ? (JSON.parse(body) as { reason?: string }).reason : undefined;
        if (status === 410 || reason === "BadDeviceToken" || reason === "Unregistered" || reason === "DeviceTokenNotForTopic") {
          return resolve("gone");
        }
        console.error("apns rejected", status, reason);
        resolve("failed");
      });
      req.on("error", () => resolve("failed"));
      req.end(payload);
    });

  try {
    const settled = await Promise.all(messages.map(async (m) => [m.token, await one(m)] as const));
    for (const [token, result] of settled) results.set(token, result);
  } finally {
    for (const s of sessions.values()) s.close();
  }
  return results;
}

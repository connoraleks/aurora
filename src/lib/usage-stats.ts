import "server-only";
import { createHash } from "node:crypto";
import { cookies } from "next/headers";
import { after } from "next/server";
import {
  TELEMETRYDECK_APP_ID,
  TELEMETRYDECK_URL,
  USAGE_CONTEXT_COOKIE,
  USAGE_EXCLUDED_USERS,
  USAGE_STATS_OPT_OUT,
  USAGE_STATS_SALT,
  buildSignal,
  decodeUsageContext,
  type PayloadArgs,
  type UsageEvent,
  type UsagePayloads,
} from "@/domain/usage-stats";
import { getViewer } from "@/lib/supabase/server";
import packageJson from "../../package.json";

/** The website's version, sent with every signal (the iPhone app sends its own). */
export const WEB_VERSION: string = packageJson.version;

/** The TelemetryDeck app id (env overrides the constant, e.g. for a test app). Empty = off. */
export function usageStatsAppId(): string {
  return process.env.NEXT_PUBLIC_TELEMETRYDECK_APP_ID || TELEMETRYDECK_APP_ID;
}

/** One-way hash of an account id: the same person gives the same value, and it can't be reversed. */
export function hashUser(userId: string): string {
  return createHash("sha256").update(`${USAGE_STATS_SALT}:${userId}`).digest("hex");
}

/** Accounts that never send (the App Review demo account), by hash. */
export function usageExcluded(clientUser: string): boolean {
  return USAGE_EXCLUDED_USERS.includes(clientUser);
}

/**
 * Whether this browser has usage stats switched off. The switch itself is saved on the account
 * (`user_settings.share_usage_stats`); the signed-in layout copies it into this cookie on every
 * page, so a server action can check it without another trip to the database.
 */
export async function usageStatsOff(): Promise<boolean> {
  return (await cookies()).get(USAGE_STATS_OPT_OUT)?.value === "off";
}

/**
 * Count something the signed-in reader did (a server action finished). Sent after the
 * response, never slows the page, and a failure is ignored. Call it before any redirect().
 */
export async function trackUsage<E extends UsageEvent>(type: E, ...payload: PayloadArgs<E>): Promise<void> {
  const appID = usageStatsAppId();
  if (!appID) return;
  const jar = await cookies();
  if (jar.get(USAGE_STATS_OPT_OUT)?.value === "off") return;
  const viewer = await getViewer();
  if (!viewer) return;
  const clientUser = hashUser(viewer.id);
  if (usageExcluded(clientUser)) return;
  const signal = buildSignal({
    appID,
    clientUser,
    type,
    platform: "web",
    appVersion: WEB_VERSION,
    context: decodeUsageContext(jar.get(USAGE_CONTEXT_COOKIE)?.value),
    testMode: process.env.VERCEL_ENV !== "production",
    payload: payload[0] as UsagePayloads[E] | undefined,
  });
  after(async () => {
    try {
      await fetch(TELEMETRYDECK_URL, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify([signal]),
        signal: AbortSignal.timeout(3000),
      });
    } catch {
      // Stats are best-effort.
    }
  });
}

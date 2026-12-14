import "server-only";
import { createHash } from "node:crypto";
import { cookies } from "next/headers";
import { after } from "next/server";
import {
  TELEMETRYDECK_APP_ID,
  TELEMETRYDECK_URL,
  USAGE_STATS_OPT_OUT,
  USAGE_STATS_SALT,
  buildSignal,
  type UsageEvent,
  type UsagePayload,
} from "@/domain/usage-stats";
import { getViewer } from "@/lib/supabase/server";

/** The TelemetryDeck app id (env overrides the constant, e.g. for a test app). Empty = off. */
export function usageStatsAppId(): string {
  return process.env.NEXT_PUBLIC_TELEMETRYDECK_APP_ID || TELEMETRYDECK_APP_ID;
}

/** One-way hash of an account id: the same person gives the same value, and it can't be reversed. */
export function hashUser(userId: string): string {
  return createHash("sha256").update(`${USAGE_STATS_SALT}:${userId}`).digest("hex");
}

/** Whether this browser has switched usage stats off in Settings. */
export async function usageStatsOff(): Promise<boolean> {
  return (await cookies()).get(USAGE_STATS_OPT_OUT)?.value === "off";
}

/**
 * Count something the signed-in reader did (a server action finished). Sent after the
 * response, never slows the page, and a failure is ignored. Call it before any redirect().
 */
export async function trackUsage(type: UsageEvent, payload?: UsagePayload): Promise<void> {
  const appID = usageStatsAppId();
  if (!appID) return;
  if (await usageStatsOff()) return;
  const viewer = await getViewer();
  if (!viewer) return;
  const signal = buildSignal({
    appID,
    clientUser: hashUser(viewer.id),
    type,
    platform: "web",
    testMode: process.env.VERCEL_ENV !== "production",
    payload,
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

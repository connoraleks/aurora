import "server-only";
import { createHash } from "node:crypto";
import { cookies } from "next/headers";
import { after } from "next/server";
import {
  TELEMETRYDECK_APP_ID,
  TELEMETRYDECK_URL,
  USAGE_EXCLUDED_USERS,
  USAGE_STATS_OPT_OUT,
  USAGE_STATS_SALT,
  accountAge,
  buildSignal,
  usageCookieOff,
  type PayloadArgs,
  type UsageEvent,
  type UsagePayloads,
} from "@/domain/usage-stats";
import { getMyProfile } from "@/lib/data";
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
  return usageCookieOff((await cookies()).get(USAGE_STATS_OPT_OUT)?.value);
}

/**
 * Count something the signed-in reader did (a server action finished). Sent after the
 * response, never slows the page, and a failure is ignored. Call it before any redirect().
 *
 * The only detail about the reader is how new the account is. The window's layout and the
 * theme are known to the browser alone, and no cookie carries them here, so signals sent from
 * the server go without them (screens, which the browser sends, have both).
 */
export async function trackUsage<E extends UsageEvent>(type: E, ...payload: PayloadArgs<E>): Promise<void> {
  const appID = usageStatsAppId();
  if (!appID) return;
  const jar = await cookies();
  if (usageCookieOff(jar.get(USAGE_STATS_OPT_OUT)?.value)) return;
  const viewer = await getViewer();
  if (!viewer) return;
  const clientUser = hashUser(viewer.id);
  if (usageExcluded(clientUser)) return;
  // Started now, while the request's cookies can still be read, but not waited for: the
  // action answers at once and the signal picks the date up afterwards. Most actions have
  // loaded the profile already, and then this is free.
  const madeAt = getMyProfile().then(
    (profile) => profile?.created_at ?? null,
    () => null,
  );
  after(async () => {
    try {
      const createdAt = await madeAt;
      const signal = buildSignal({
        appID,
        clientUser,
        type,
        platform: "web",
        appVersion: WEB_VERSION,
        context: createdAt ? { accountAge: accountAge(createdAt) } : undefined,
        testMode: process.env.VERCEL_ENV !== "production",
        payload: payload[0] as UsagePayloads[E] | undefined,
      });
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

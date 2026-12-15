"use client";

import { usePathname } from "next/navigation";
import { useEffect } from "react";
import { TELEMETRYDECK_URL, USAGE_STATS_OPT_OUT, buildSignal, screenName } from "@/domain/usage-stats";

function optedOut(): boolean {
  return document.cookie.split("; ").some((c) => c === `${USAGE_STATS_OPT_OUT}=off`);
}

/**
 * One id per page load, so TelemetryDeck can tell visits apart. Not tied to the person, and
 * kept in memory only: nothing is written to the device for stats (no cookie, no storage),
 * which is what EU cookie rules ask of anything a site doesn't strictly need.
 */
let visitId: string | null = null;
function sessionId(): string {
  visitId ??= crypto.randomUUID();
  return visitId;
}

/**
 * Counts which screens people open (see src/domain/usage-stats.ts for what's sent). Renders
 * nothing; does nothing without an app id or when switched off in Settings.
 */
export function UsageStats({ appId, clientUser, testMode }: { appId: string; clientUser: string; testMode: boolean }) {
  const pathname = usePathname();
  useEffect(() => {
    if (!appId || !pathname || optedOut()) return;
    const signal = buildSignal({
      appID: appId,
      clientUser,
      sessionID: sessionId(),
      type: "Screen.viewed",
      platform: "web",
      testMode,
      payload: { "Screen.name": screenName(pathname) },
    });
    fetch(TELEMETRYDECK_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json; charset=utf-8" },
      body: JSON.stringify([signal]),
      keepalive: true,
    }).catch(() => {});
  }, [appId, clientUser, testMode, pathname]);
  return null;
}

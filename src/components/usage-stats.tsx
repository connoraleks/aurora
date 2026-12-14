"use client";

import { usePathname } from "next/navigation";
import { useEffect } from "react";
import { TELEMETRYDECK_URL, USAGE_STATS_OPT_OUT, buildSignal, screenName } from "@/domain/usage-stats";

function optedOut(): boolean {
  return document.cookie.split("; ").some((c) => c === `${USAGE_STATS_OPT_OUT}=off`);
}

/** One id per browser tab, so TelemetryDeck can tell visits apart. Not tied to the person. */
function sessionId(): string {
  const key = "aurora-usage-session";
  let id = sessionStorage.getItem(key);
  if (!id) {
    id = crypto.randomUUID();
    sessionStorage.setItem(key, id);
  }
  return id;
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

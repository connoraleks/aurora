"use client";

import { useRouter } from "next/navigation";
import { useEffect } from "react";
import { saveTimeZoneAction } from "@/app/(app)/notifications/actions";

/**
 * Keeps a `tz` cookie set to the browser's time zone, so server-rendered stats know where
 * the reader's days start and end. Refreshes once when it changes (first visit, travel).
 * Also saves it to the account (`saved` is what's stored), so push and email write meeting
 * times in the reader's zone.
 */
export function TimeZoneSync({ saved }: { saved?: string | null }) {
  const router = useRouter();
  useEffect(() => {
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    if (!zone) return;
    const current = document.cookie.match(/(?:^|;\s*)tz=([^;]*)/)?.[1];
    const changed = !current || decodeURIComponent(current) !== zone;
    if (changed) document.cookie = `tz=${encodeURIComponent(zone)}; path=/; max-age=31536000; samesite=lax`;
    const refresh = () => {
      // A page that sends you elsewhere (Home, to Make it yours) loads the next one in full, which a
      // refresh would call off. Next.js's own timer for it would then take you there a second later,
      // wherever you are by then. The page it loads reads the cookie anyway.
      if (changed && !document.getElementById("__next-page-redirect")) router.refresh();
    };
    // Not both at once: a refresh waiting for the save would run after the page has sent you on.
    if (saved !== undefined && zone !== saved) void saveTimeZoneAction(zone).catch(() => undefined).then(refresh);
    else refresh();
  }, [router, saved]);
  return null;
}

"use client";

import { useRouter } from "next/navigation";
import { useEffect } from "react";

/**
 * Keeps a `tz` cookie set to the browser's time zone, so server-rendered stats know where
 * the reader's days start and end. Refreshes once when it changes (first visit, travel).
 */
export function TimeZoneSync() {
  const router = useRouter();
  useEffect(() => {
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    const current = document.cookie.match(/(?:^|;\s*)tz=([^;]*)/)?.[1];
    if (!zone || (current && decodeURIComponent(current) === zone)) return;
    document.cookie = `tz=${encodeURIComponent(zone)}; path=/; max-age=31536000; samesite=lax`;
    router.refresh();
  }, [router]);
  return null;
}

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
    if (zone && saved !== undefined && zone !== saved) void saveTimeZoneAction(zone);
    const current = document.cookie.match(/(?:^|;\s*)tz=([^;]*)/)?.[1];
    if (!zone || (current && decodeURIComponent(current) === zone)) return;
    document.cookie = `tz=${encodeURIComponent(zone)}; path=/; max-age=31536000; samesite=lax`;
    router.refresh();
  }, [router, saved]);
  return null;
}

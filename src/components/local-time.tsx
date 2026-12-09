"use client";

import { useSyncExternalStore } from "react";
import { formatMeetingTime } from "@/domain/meetings";

const noopSubscribe = () => () => {};
const browserZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;
const serverZone = () => null;

/** "Your time: …" when the viewer's zone differs from the organiser's. Renders nothing on the server. */
export function LocalTime({ iso, organiserZone }: { iso: string; organiserZone: string }) {
  const zone = useSyncExternalStore(noopSubscribe, browserZone, serverZone);
  if (!zone) return null;
  const mine = formatMeetingTime(iso, zone, { withZone: true });
  if (mine === formatMeetingTime(iso, organiserZone, { withZone: true })) return null;
  return <span className="text-sm text-ink-muted">Your time: {mine}</span>;
}

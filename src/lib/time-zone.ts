import "server-only";

import { cookies } from "next/headers";
import { isValidTimeZone } from "@/domain/meetings";

/** Cookie the browser keeps set to its IANA zone (see components/time-zone-sync). */
export const TIME_ZONE_COOKIE = "tz";

/** The viewer's time zone for day boundaries (streaks, "today"), or UTC until the browser reports it. */
export async function getViewerTimeZone(): Promise<string> {
  const value = (await cookies()).get(TIME_ZONE_COOKIE)?.value;
  return value && isValidTimeZone(value) ? value : "UTC";
}

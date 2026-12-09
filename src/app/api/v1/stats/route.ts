import { NextResponse } from "next/server";
import { isValidTimeZone } from "@/domain/meetings";
import { loadReadingStats } from "@/lib/stats";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/stats?tz=Europe/London — the signed-in reader's streaks, weekly and yearly
 * totals and activity heatmap. `tz` (IANA zone) decides where days start; defaults to UTC.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const tz = new URL(request.url).searchParams.get("tz") ?? "UTC";
  if (!isValidTimeZone(tz)) return NextResponse.json({ error: "invalid_time_zone" }, { status: 400 });

  const stats = await loadReadingStats(auth.supabase, auth.userId, tz);
  return NextResponse.json(stats, { headers: { "Cache-Control": "private, no-store" } });
}

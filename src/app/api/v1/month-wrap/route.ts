import { NextResponse } from "next/server";
import { isValidTimeZone } from "@/domain/meetings";
import { loadMonthWraps } from "@/lib/share-cards";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/month-wrap?tz=America/New_York → { months: MonthWrapSummary[] }
 *
 * The months a monthly wrap can be made for (this month and the eleven before it, newest
 * first, empty months left out), each with what its numbers would say, so the iPhone app can
 * offer the same choices as the website. The picture itself is POST /api/v1/share-card with
 * kind "month". Days start in `tz` (UTC when left out).
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const tz = new URL(request.url).searchParams.get("tz") ?? "UTC";
  if (tz.length > 64 || !isValidTimeZone(tz)) return NextResponse.json({ error: "invalid_time_zone" }, { status: 400 });
  try {
    const months = await loadMonthWraps(auth.supabase, auth.userId, tz);
    return NextResponse.json({ months }, { headers: { "Cache-Control": "private, no-store" } });
  } catch {
    return NextResponse.json({ error: "failed" }, { status: 500 });
  }
}

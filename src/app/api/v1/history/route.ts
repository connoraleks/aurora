import { NextResponse } from "next/server";
import { isValidTimeZone } from "@/domain/meetings";
import { loadHistoryMonth } from "@/lib/history";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/history?month=2026-12&tz=Europe/London — a month of the signed-in reader's
 * reading history for the iPhone app: each day with an entry, how dark its square is, what it
 * amounted to in words, and its books with their log entries. `month` defaults to this month
 * and is never after it; `tz` (IANA zone) decides where days start and defaults to UTC.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const params = new URL(request.url).searchParams;
  const tz = params.get("tz") ?? "UTC";
  if (!isValidTimeZone(tz)) return NextResponse.json({ error: "invalid_time_zone" }, { status: 400 });

  const history = await loadHistoryMonth(auth.supabase, auth.userId, tz, params.get("month"));
  return NextResponse.json(history, { headers: { "Cache-Control": "private, no-store" } });
}

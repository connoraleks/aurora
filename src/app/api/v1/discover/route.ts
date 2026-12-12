import { NextResponse } from "next/server";
import { loadDiscover } from "@/lib/discovery";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/discover — the reader's suggestion rows for Library → Discover:
 * { rows: [{ id, title, note, items: [{ key, bookId, candidate, reason, people, rating, pages, moods }] }] }.
 * `?quick=1` returns the fast rows only, for Home's "Find your next read" card.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const quick = new URL(request.url).searchParams.get("quick") === "1";
  const rows = await loadDiscover(auth.supabase, auth.userId, { quick });
  return NextResponse.json({ rows }, { headers: { "Cache-Control": "private, no-store" } });
}

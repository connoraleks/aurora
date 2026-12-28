import { NextResponse } from "next/server";
import { loadAwards } from "@/lib/awards";
import { authenticateRequest } from "@/lib/supabase/request";

// Covers nobody picked yet are looked up after the answer is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

/**
 * GET /api/v1/awards: every award for the Book awards page, in order: { awards: [{ slug, name,
 * about, group, latest: { year, item } | null, read, total }] }, `item` as in /api/v1/discover.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  return NextResponse.json({ awards: await loadAwards(auth.supabase, auth.userId) }, { headers: { "Cache-Control": "private, no-store" } });
}

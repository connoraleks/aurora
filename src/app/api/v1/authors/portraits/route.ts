import { NextResponse } from "next/server";
import { FAVORITES_MAX, cleanNames } from "@/domain/profile-showcase";
import { authorPortraits } from "@/lib/authors";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/authors/portraits?name=Stephen+King&name=Andy+Weir — a photo address for each
 * favorite author on a profile (up to 5), null when the catalog has none. An author the catalog
 * didn't answer about is left out. Signed-in only (cookie or bearer).
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const names = cleanNames(new URL(request.url).searchParams.getAll("name"));
  if (names.length === 0) return NextResponse.json({ portraits: {} });
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();
  const portraits = await authorPortraits(names);
  const whole = Object.keys(portraits).length === Math.min(names.length, FAVORITES_MAX);
  return NextResponse.json({ portraits }, { headers: { "Cache-Control": whole ? "private, max-age=86400" : "no-store" } });
}

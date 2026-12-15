import { NextResponse } from "next/server";
import { MetronError, searchComics } from "@/lib/metron";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/comics/search?q=saga+12 — comic series (and the typed issue) from Metron.
 * Signed-in only (cookie or bearer), so it can't be used as an open proxy.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const q = new URL(request.url).searchParams.get("q") ?? "";
  if (q.trim().length < 2) return NextResponse.json({ series: [], issues: [] });
  if (!(await withinRateLimit(auth.supabase, "comics"))) return rateLimited();
  try {
    const found = await searchComics(q);
    return NextResponse.json(found, { headers: { "Cache-Control": "private, max-age=300" } });
  } catch (error) {
    const message = error instanceof MetronError ? error.message : "Comic search isn't responding.";
    return NextResponse.json({ error: message }, { status: 503 });
  }
}

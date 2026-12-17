import { NextResponse } from "next/server";
import { z } from "zod";
import { COMIC_KINDS } from "@/domain/comics";
import { tradesCollecting } from "@/lib/comics";
import { MetronError, seriesIssues } from "@/lib/metron";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

const query = z.object({
  name: z.string().trim().min(1).max(300),
  kind: z.enum(COMIC_KINDS).default("issue"),
  page: z.coerce.number().int().min(1).max(50).default(1),
});

/**
 * GET /api/v1/comics/series/:metronSeriesId?name=Saga (2012)&kind=issue&page=1 — a page of a
 * series' issues, plus `inTrades`: the ones a trade on the reader's shelf already collects
 * (Metron issue id → that trade's title).
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/comics/series/[seriesId]">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { seriesId } = await ctx.params;
  const params = query.safeParse(Object.fromEntries(new URL(request.url).searchParams));
  if (!/^\d{1,12}$/.test(seriesId) || !params.success) return NextResponse.json({ error: "bad request" }, { status: 400 });
  if (!(await withinRateLimit(auth.supabase, "comics"))) return rateLimited();
  try {
    const found = await seriesIssues({ metronSeriesId: seriesId, name: params.data.name, kind: params.data.kind }, params.data.page);
    const inTrades = await tradesCollecting(auth.supabase, auth.userId, found.issues.map((i) => i.metronId));
    // Not cached: what's on the reader's shelf changes as they add things.
    return NextResponse.json({ ...found, inTrades }, { headers: { "Cache-Control": "private, no-store" } });
  } catch (error) {
    const message = error instanceof MetronError ? error.message : "Comic search isn't responding.";
    return NextResponse.json({ error: message }, { status: 503 });
  }
}

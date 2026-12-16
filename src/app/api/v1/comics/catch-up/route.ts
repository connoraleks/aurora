import { NextResponse } from "next/server";
import { z } from "zod";
import { COMIC_KINDS, SERIES_ADD_STATUSES } from "@/domain/comics";
import { addSeries } from "@/lib/comics";
import { MetronError } from "@/lib/metron";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

const body = z.object({
  metronSeriesId: z.string().regex(/^\d{1,12}$/),
  seriesName: z.string().trim().min(1).max(300),
  kind: z.enum(COMIC_KINDS).default("issue"),
  /** Issues up to this number; left out (or null) for the whole series. */
  through: z.number().min(0).max(9999.99).nullable().default(null),
  status: z.enum(SERIES_ADD_STATUSES).default("finished"),
  finishedOn: z.iso.date().nullable().default(null),
});

/**
 * POST /api/v1/comics/catch-up — add a series' issues to the library in one step: every
 * issue up to `through` (or all of them) as read, or as Want to read. `marked` counts the
 * issues that changed.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const parsed = body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "bad request" }, { status: 400 });
  if (!(await withinRateLimit(auth.supabase, "comics"))) return rateLimited();
  const { metronSeriesId, seriesName, kind, through, status, finishedOn } = parsed.data;
  try {
    const result = await addSeries(auth.supabase, { metronSeriesId, name: seriesName, kind }, { through, status, finishedOn: status === "finished" ? finishedOn : null });
    return NextResponse.json({ marked: result.added, issues: result.issues });
  } catch (error) {
    const message = error instanceof MetronError ? error.message : "Couldn't add that series.";
    return NextResponse.json({ error: message }, { status: 503 });
  }
}

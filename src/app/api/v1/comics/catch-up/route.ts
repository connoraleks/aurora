import { NextResponse } from "next/server";
import { z } from "zod";
import { COMIC_KINDS } from "@/domain/comics";
import { catchUpSeries } from "@/lib/comics";
import { MetronError } from "@/lib/metron";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

const body = z.object({
  metronSeriesId: z.string().regex(/^\d{1,12}$/),
  seriesName: z.string().trim().min(1).max(300),
  kind: z.enum(COMIC_KINDS).default("issue"),
  through: z.number().min(0).max(9999.99),
  finishedOn: z.iso.date().nullable().default(null),
});

/** POST /api/v1/comics/catch-up — mark every issue of a series up to `through` read. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const parsed = body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "bad request" }, { status: 400 });
  if (!(await withinRateLimit(auth.supabase, "comics"))) return rateLimited();
  const { metronSeriesId, seriesName, kind, through, finishedOn } = parsed.data;
  try {
    const result = await catchUpSeries(auth.supabase, { metronSeriesId, name: seriesName, kind }, through, finishedOn);
    return NextResponse.json(result);
  } catch (error) {
    const message = error instanceof MetronError ? error.message : "Couldn't mark those issues read.";
    return NextResponse.json({ error: message }, { status: 503 });
  }
}

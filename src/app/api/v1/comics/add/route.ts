import { NextResponse } from "next/server";
import { z } from "zod";
import { COMIC_KINDS } from "@/domain/comics";
import { addComicIssue } from "@/lib/comics";
import { authenticateRequest } from "@/lib/supabase/request";

const body = z.object({
  metronId: z.string().regex(/^\d{1,12}$/),
  metronSeriesId: z.string().regex(/^\d{1,12}$/),
  seriesName: z.string().trim().min(1).max(300),
  number: z.string().trim().min(1).max(20),
  position: z.number().min(0).max(9999.99).nullable(),
  title: z.string().trim().min(1).max(500),
  coverUrl: z.string().regex(/^https:\/\//).max(1000).nullable(),
  publishedYear: z.number().int().min(1).max(3000).nullable(),
  kind: z.enum(COMIC_KINDS),
});

/**
 * POST /api/v1/comics/add — save a Metron issue (from search or a series list) in the
 * catalog with its details, and return its book id. Shelving is the client's next step,
 * the same as any book. For a collected edition, `collects` says how many of the issues it
 * reprints the reader has already read ({ label, total, read }), else null.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const parsed = body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "bad request" }, { status: 400 });
  const added = await addComicIssue(
    auth.supabase,
    { ...parsed.data, storeDate: null, pageCount: null, authors: [], isbn13: null },
    auth.userId,
  );
  if (!added) return NextResponse.json({ error: "Couldn't save that comic." }, { status: 500 });
  return NextResponse.json(added);
}

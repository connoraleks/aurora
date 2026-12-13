import { NextResponse } from "next/server";
import { z } from "zod";
import { importOverview, importSourceSchema, startImport } from "@/lib/imports";
import { authenticateRequest } from "@/lib/supabase/request";

/** GET /api/v1/imports — recent imports and the matches waiting for a check. */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  return NextResponse.json(await importOverview(auth.supabase, auth.userId));
}

const startSchema = z.object({
  source: importSourceSchema,
  fileName: z.string().max(200).default(""),
  total: z.number().int().min(0).max(100_000),
});

/** POST /api/v1/imports — start one ({source, fileName, total}); returns {id}. */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const body = startSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return NextResponse.json({ error: "Bad request." }, { status: 400 });
  const result = await startImport(auth.supabase, body.data.source, body.data.fileName, body.data.total);
  return NextResponse.json(result, { status: "error" in result ? 429 : 200 });
}

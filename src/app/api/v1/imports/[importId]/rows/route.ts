import { after, NextResponse } from "next/server";
import { z } from "zod";
import { preferredLanguage } from "@/domain/covers";
import { refreshShelfCovers } from "@/lib/covers";
import { importChunkSchema, importRows, MAX_IMPORT_ROWS } from "@/lib/imports";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * POST /api/v1/imports/:id/rows — match and save up to 25 rows ({rows, options}) from
 * /api/v1/imports/parse. Options (want-to-read list, reviews) are applied here.
 */
export async function POST(request: Request, ctx: RouteContext<"/api/v1/imports/[importId]/rows">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "Sign in again." }, { status: 401 });
  const id = z.uuid().safeParse((await ctx.params).importId);
  const body = importChunkSchema.safeParse(await request.json().catch(() => null));
  if (!id.success || !body.success) return NextResponse.json({ error: "Some books didn't come through." }, { status: 400 });
  const lang = preferredLanguage(request.headers.get("accept-language"));
  const result = await importRows(auth.supabase, id.data, "goodreads", body.data.rows, lang, body.data.options);
  // Covers for the new books, once this response is sent.
  after(() => refreshShelfCovers(auth.supabase, auth.userId, lang, MAX_IMPORT_ROWS).then(() => undefined, () => undefined));
  return NextResponse.json(result);
}

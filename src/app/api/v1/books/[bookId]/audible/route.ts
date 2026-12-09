import { NextResponse } from "next/server";
import { z } from "zod";
import { asinFromInput } from "@/domain/audible";
import { fetchAudibleChapters, searchAudible } from "@/lib/audible";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET  /api/v1/books/:bookId/audible?q=project hail mary — Audible editions to pick from.
 * POST /api/v1/books/:bookId/audible { "asin": "B08G9PRS1K" } — save that edition's chapter
 *      times (from Audnexus) on the book. Signed-in readers of the book only (RPC checks).
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const q = new URL(request.url).searchParams.get("q") ?? "";
  const asin = asinFromInput(q);
  const results = asin ? [{ asin, title: `ASIN ${asin}`, authors: [], narrators: [], runtimeSeconds: null }] : await searchAudible(q);
  return NextResponse.json({ results }, { headers: { "Cache-Control": "private, max-age=300" } });
}

export async function POST(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/audible">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  const body = z.object({ asin: z.string().max(300) }).safeParse(await request.json().catch(() => null));
  const asin = body.success ? asinFromInput(body.data.asin) : null;
  if (!z.uuid().safeParse(bookId).success || !asin) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const found = await fetchAudibleChapters(asin);
  if (!found) return NextResponse.json({ error: "no chapter times for that edition" }, { status: 404 });
  const { data, error } = await auth.supabase.rpc("set_book_chapters", {
    p_book: bookId,
    p_kind: "audio",
    p_chapters: found.chapters,
    p_source: "audnexus",
    p_audio_seconds: found.runtimeSeconds,
    p_audible_asin: asin,
  });
  if (error) return NextResponse.json({ error: error.message }, { status: error.code === "42501" ? 403 : 400 });
  return NextResponse.json({ saved: data, runtimeSeconds: found.runtimeSeconds });
}

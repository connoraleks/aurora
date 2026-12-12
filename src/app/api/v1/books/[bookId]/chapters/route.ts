import { NextResponse } from "next/server";
import { z } from "zod";
import { parseChapterLines } from "@/domain/chapters";
import { parseDuration } from "@/domain/progress";
import { authenticateRequest } from "@/lib/supabase/request";

const bodySchema = z.object({
  kind: z.enum(["text", "audio"]),
  lines: z.string().max(60_000),
  totalPages: z.number().int().min(1).max(50_000).nullish(),
  audioLength: z.string().max(20).nullish(),
});

/**
 * POST /api/v1/books/:bookId/chapters { kind, lines, totalPages?, audioLength? }
 * Saves a typed-in chapter list, one per line, like the book page's editor (an empty
 * list clears it). Lets the iPhone app share the website's parser. Readers of the book only.
 */
export async function POST(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/chapters">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  const body = bodySchema.safeParse(await request.json().catch(() => null));
  if (!z.uuid().safeParse(bookId).success || !body.success) {
    return NextResponse.json({ error: "Check what you entered." }, { status: 400 });
  }
  const { kind, lines, totalPages, audioLength } = body.data;

  const result = parseChapterLines(kind, lines, totalPages ?? null);
  if ("error" in result) return NextResponse.json({ error: result.error }, { status: 400 });
  let seconds: number | null = null;
  if (kind === "audio" && result.chapters.length) {
    seconds = parseDuration(audioLength ?? "");
    if (!seconds) return NextResponse.json({ error: "Enter the audiobook's length, like 16:10 or 16h 10m." }, { status: 400 });
  }

  const { error } = await auth.supabase.rpc("set_book_chapters", {
    p_book: bookId,
    p_kind: kind,
    p_chapters: result.chapters,
    p_source: "manual",
    p_audio_seconds: seconds,
  });
  if (error) {
    const message = error.message.includes("shelf") ? "Add the book to your library first." : "Couldn't save the chapters.";
    return NextResponse.json({ error: message }, { status: error.code === "42501" ? 403 : 400 });
  }
  return NextResponse.json({ saved: result.chapters.length });
}

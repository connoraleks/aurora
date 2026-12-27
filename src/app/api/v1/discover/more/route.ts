import { NextResponse } from "next/server";
import { z } from "zod";
import { loadMoreLike } from "@/lib/discovery";
import { authenticateRequest } from "@/lib/supabase/request";

// Covers nobody picked yet are looked up after the answer is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

/**
 * GET /api/v1/discover/more?title=…&author=…[&author=…][&book=<uuid>][&ol=OL123W] —
 * "More like this": { rows } in the same shape as /api/v1/discover.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const params = new URL(request.url).searchParams;
  const title = (params.get("title") ?? "").trim().slice(0, 500);
  if (!title) return NextResponse.json({ error: "title is required" }, { status: 400 });
  const ol = params.get("ol");
  const rows = await loadMoreLike(auth.supabase, auth.userId, {
    bookId: z.uuid().safeParse(params.get("book")).data ?? null,
    openLibraryId: ol && /^OL\d+W$/.test(ol) ? ol : null,
    title,
    authors: params
      .getAll("author")
      .slice(0, 3)
      .map((a) => a.slice(0, 200)),
  });
  return NextResponse.json({ rows }, { headers: { "Cache-Control": "private, no-store" } });
}

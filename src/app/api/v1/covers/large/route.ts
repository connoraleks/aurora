import { NextResponse } from "next/server";
import { coverIdFromUrl } from "@/domain/covers";
import { largeCoverArt } from "@/lib/cover-art";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/covers/large?url=https://covers.openlibrary.org/b/id/123-L.jpg
 *   → { url, width, height, source } — the biggest copy of that same cover art, for big
 *   displays (the iPhone's widgets, book page and full-screen cover). Covers that aren't
 *   Open Library's come back unchanged with no size.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const url = new URL(request.url).searchParams.get("url") ?? "";
  if (url.length > 300) return NextResponse.json({ error: "bad request" }, { status: 400 });
  const coverId = coverIdFromUrl(url);
  if (coverId === null) return NextResponse.json({ url, width: null, height: null, source: null });
  try {
    const art = await largeCoverArt(coverId);
    return NextResponse.json(art ?? { url, width: null, height: null, source: null }, {
      headers: { "Cache-Control": "private, max-age=604800" },
    });
  } catch {
    // A source didn't answer: keep the cover as it is and try again another time.
    return NextResponse.json({ url, width: null, height: null, source: null }, { headers: { "Cache-Control": "no-store" } });
  }
}

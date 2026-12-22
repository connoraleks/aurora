import { NextResponse } from "next/server";
import { authenticateRequest } from "@/lib/supabase/request";
import { fillPalettes, lookUpPalettes, paletteUrls, PALETTES_PER_VISIT } from "@/lib/spine-colors";

// Reading a couple of dozen covers can take a while the first time.
export const maxDuration = 60;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * POST /api/v1/spine-colors  { user?: uuid }
 *   → { palettes: { [coverUrl]: { base, accent, ink } }, pending: number }
 *
 * The spine colors of every cover on a bookcase you can see (your own, or the reader's you
 * name), working out up to two dozen missing ones on the way. The iPhone app asks here for its
 * Spines view; `pending` > 0 means asking again later finds more. The covers come from the
 * shelf as row-level security lets you see it, never from the request.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const body = (await request.json().catch(() => ({}))) as { user?: unknown };
  const user = typeof body.user === "string" && UUID.test(body.user) ? body.user : auth.userId;

  const { data, error } = await auth.supabase
    .from("user_books")
    .select("cover_url, book:books(cover_url)")
    .eq("user_id", user)
    .limit(5000);
  if (error) return NextResponse.json({ error: "unavailable" }, { status: 503 });
  const urls = paletteUrls(
    (data ?? []).map((row) => {
      const book = (Array.isArray(row.book) ? row.book[0] : row.book) as { cover_url: string | null } | null;
      return (row.cover_url as string | null) ?? book?.cover_url ?? null;
    }),
  );
  const { palettes, missing } = await lookUpPalettes(auth.supabase, urls);
  const found = missing.length ? await fillPalettes(missing, PALETTES_PER_VISIT) : {};
  return NextResponse.json(
    { palettes: { ...palettes, ...found }, pending: Math.max(0, missing.length - PALETTES_PER_VISIT) },
    { headers: { "cache-control": "no-store" } },
  );
}

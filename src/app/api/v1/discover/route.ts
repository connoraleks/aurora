import { NextResponse } from "next/server";
import { LENGTHS, type DiscoverFilters, type LengthFilter } from "@/domain/discovery";
import { GENRES } from "@/domain/genres";
import { loadDiscover } from "@/lib/discovery";
import { authenticateRequest } from "@/lib/supabase/request";

// "Picked for you" is made after the response, which needs a little longer.
export const maxDuration = 120;

/**
 * GET /api/v1/discover — the reader's suggestion rows for Library → Discover:
 * { rows: [{ id, title, note, items: [{ key, bookId, candidate, reason, people, rating, pages, moods,
 *   genres, social, onShelf }] }] }.
 * `?quick=1` returns the fast rows only, for Home's "Find your next read" card.
 * `?genre=fantasy&length=short` narrows every row (genre slugs from src/domain/genres.ts).
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const params = new URL(request.url).searchParams;
  const quick = params.get("quick") === "1";
  const g = params.get("genre");
  const l = params.get("length");
  const filters: DiscoverFilters = {
    genre: g && GENRES.some((x) => x.slug === g) ? g : null,
    length: l && l in LENGTHS ? (l as LengthFilter) : null,
  };
  const rows = await loadDiscover(auth.supabase, auth.userId, { quick, filters });
  return NextResponse.json({ rows }, { headers: { "Cache-Control": "private, no-store" } });
}

import { NextResponse } from "next/server";
import { z } from "zod";
import { loadClubWishlistRows, loadListPrivacy } from "@/lib/club-wishlists";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/clubs/<id>/wishlists: what the other members want to read, as { rows, note, privacy }
 * with rows in the same shape as /api/v1/discover ("You might like these", then one per member),
 * and what bringing your own list shows of it. The database decides whose books may show;
 * somebody outside the club gets no rows.
 */
export async function GET(request: Request, { params }: RouteContext<"/api/v1/clubs/[clubId]/wishlists">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) return NextResponse.json({ error: "not_found" }, { status: 404 });
  const [page, privacy] = await Promise.all([
    loadClubWishlistRows(auth.supabase, auth.userId, clubId),
    loadListPrivacy(auth.supabase, auth.userId),
  ]);
  return NextResponse.json({ ...page, privacy }, { headers: { "Cache-Control": "private, no-store" } });
}

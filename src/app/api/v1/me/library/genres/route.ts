import { NextResponse } from "next/server";
import { fillLibraryGenres } from "@/lib/genre-catch-up";
import { authenticateRequest } from "@/lib/supabase/request";

// Room for a handful of catalog lookups.
export const maxDuration = 60;

/**
 * POST /api/v1/me/library/genres — looks up genres for a few of the reader's books that
 * were never looked up (the iPhone app calls it while the Library is arranged by genre,
 * until `remaining` is 0 or a call checks nothing). Returns { checked, found, remaining }.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  return NextResponse.json(await fillLibraryGenres(auth.supabase, auth.userId));
}

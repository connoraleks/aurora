import { NextResponse } from "next/server";
import { preferredLanguage } from "@/domain/covers";
import { refreshShelfCovers } from "@/lib/covers";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * POST /api/v1/books/refresh-covers — fix the covers of a few not-yet-checked books on the
 * reader's shelf (wrong-language or large-print editions). The website does this on its
 * own after showing the shelf; the iPhone app calls it after loading the shelf.
 * Returns how many books it looked at (call again while that equals the batch size) and
 * how many covers changed (reload the shelf when above zero).
 */
// Each book takes a few Open Library requests one after another; give a batch room to finish.
export const maxDuration = 60;
const BATCH = 25;

export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const result = await refreshShelfCovers(
    auth.supabase,
    auth.userId,
    preferredLanguage(request.headers.get("accept-language")),
    BATCH,
    40_000,
  );
  // Older iPhone builds call again while `checked` equals `batch`: when there's more to do,
  // say the batch was what we got through.
  return NextResponse.json({ ...result, batch: result.more ? result.checked || BATCH : BATCH });
}

import { NextResponse } from "next/server";
import { z } from "zod";
import { loadGift } from "@/lib/give-a-book";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/:bookId/gift?to=username — the ways to give a friend a book on their
 * want-to-read list, for the iPhone app's "Give to …" sheet. 404 unless they are the caller's
 * friend and the caller can see the book there. The app offers it only on the US App Store
 * and says so with `&storefront=USA`; links carry referral codes only then, as in
 * /api/v1/books/:id/copies. The Android app sends `&print=1`: only the printed book, no choices
 * when none is sold in the US, and 503 when nobody could say.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/gift">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  const query = new URL(request.url).searchParams;
  const to = query.get("to");
  if (!z.uuid().safeParse(bookId).success || !to) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const surface = query.get("storefront") === "USA" ? "app_us" : "app";
  const gift = await loadGift(auth.supabase, auth.userId, bookId, to, surface, { print: query.get("print") === "1" });
  if (gift === undefined) return NextResponse.json({ error: "unavailable" }, { status: 503 });
  if (!gift) return NextResponse.json({ error: "not found" }, { status: 404 });
  return NextResponse.json({ gift }, { headers: { "Cache-Control": "no-store" } });
}

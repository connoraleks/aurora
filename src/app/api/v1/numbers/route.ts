import { NextResponse } from "next/server";
import { bookOrders } from "@/domain/book-numbers";
import { isValidTimeZone } from "@/domain/meetings";
import { loadBookNumbers } from "@/lib/book-numbers";
import { authenticateRequest } from "@/lib/supabase/request";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * GET /api/v1/numbers?reader=<id>&scope=2026&tz=Europe/London — a reader's books in numbers:
 * what they finished, counted by rating, genre, author, decade and length, with the books
 * behind every count. `reader` defaults to you; somebody else's are answered only when you
 * can see their library (404 otherwise). `scope` is a year or "all"; without it, this year
 * when something was finished in it. `tz` decides which year "this year" is.
 *
 * `orders` lists the books in the other orders a list of them can take, so the iPhone app
 * sorts by it and has no ordering rule of its own. `part=teaser` answers with only the few
 * lines a card or a profile shows.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const params = new URL(request.url).searchParams;
  const tz = params.get("tz") ?? "UTC";
  if (!isValidTimeZone(tz)) return NextResponse.json({ error: "invalid_time_zone" }, { status: 400 });
  const reader = params.get("reader") ?? auth.userId;
  if (!UUID.test(reader)) return NextResponse.json({ error: "invalid_reader" }, { status: 400 });

  const answer = await loadBookNumbers(auth.supabase, auth.userId, reader, params.get("scope"), tz);
  if (!answer) return NextResponse.json({ error: "not_found" }, { status: 404 });
  const headers = { "Cache-Control": "private, no-store" };
  if (params.get("part") === "teaser") {
    return NextResponse.json({ teaser: answer.teaser, datesShown: answer.datesShown }, { headers });
  }
  return NextResponse.json({ ...answer, orders: bookOrders(answer.numbers) }, { headers });
}

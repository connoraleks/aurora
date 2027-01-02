import { NextResponse } from "next/server";
import { z } from "zod";
import { loadGetACopy } from "@/lib/book-sources";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/books/:bookId/copies — the "Get a copy" card for the iPhone app: a free
 * public-domain ebook when there is one, then groups of links (free editions, library apps, ebook stores,
 * audiobook stores) with what we know about DRM for each. `card` is null for comics.
 * The first request for a book looks its free editions and publisher up and saves them.
 * The app hides groups marked `purchase` outside the US App Store. Newer apps send
 * `?storefront=USA` on the US store; store links carry referral codes only then, because
 * elsewhere the app hides the note that says so. An app that downloads a free ebook through
 * Project Gutenberg's catalog sends `?downloads=gutenberg`; the rest (1.3 and older, which would
 * fetch the file without it) get a link to the book's page. The Android app sends `?print=1` on a
 * phone set to the US: a `print` group leads to one printed edition, the only shop it shows.
 */
export async function GET(request: Request, ctx: RouteContext<"/api/v1/books/[bookId]/copies">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { bookId } = await ctx.params;
  if (!z.uuid().safeParse(bookId).success) return NextResponse.json({ error: "bad request" }, { status: 400 });

  const params = new URL(request.url).searchParams;
  const result = await loadGetACopy(auth.supabase, bookId, params.get("storefront") === "USA" ? "app_us" : "app", {
    catalogDownloads: params.get("downloads") === "gutenberg",
    print: params.get("print") === "1",
  });
  if (!result) return NextResponse.json({ error: "not found" }, { status: 404 });
  return NextResponse.json(
    { card: result.card },
    // Until every catalog has answered, the next visit should ask again.
    { headers: { "Cache-Control": result.settled ? "private, max-age=3600" : "no-store" } },
  );
}

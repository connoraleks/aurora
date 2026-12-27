import { NextResponse } from "next/server";
import { z } from "zod";
import { LIBRARY_ADD_ERRORS } from "@/domain/club-library";
import { preferredLanguage } from "@/domain/covers";
import { addToClubLibrary, libraryAddSchema } from "@/lib/club-library";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * POST /api/v1/clubs/:clubId/library with { bookId } or { candidate } from /api/v1/books/free: puts
 * a free book in the club's library. The iPhone app takes one off with a plain delete.
 */
export async function POST(request: Request, { params }: RouteContext<"/api/v1/clubs/[clubId]/library">) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const club = z.uuid().safeParse((await params).clubId);
  const body = libraryAddSchema.safeParse(await request.json().catch(() => null));
  if (!club.success || !body.success) return NextResponse.json({ error: "bad_request" }, { status: 400 });
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();

  const added = await addToClubLibrary(auth.supabase, club.data, body.data, preferredLanguage(request.headers.get("accept-language")));
  if ("error" in added) {
    const status = added.error === "unreachable" ? 503 : added.error === "failed" ? 500 : 422;
    return NextResponse.json({ error: LIBRARY_ADD_ERRORS[added.error], code: added.error }, { status });
  }
  return NextResponse.json({ bookId: added.bookId });
}

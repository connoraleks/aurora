import { NextResponse } from "next/server";
import { isOpenLibraryAuthorKey } from "@/domain/author-search";
import { preferredLanguage } from "@/domain/covers";
import { bioOf, findAuthor, friendsOfAuthor, isFavoriteAuthor, withWhatWeKnow, worksByAuthor } from "@/lib/authors";
import { rateLimited, withinRateLimit } from "@/lib/rate-limit";
import { authenticateRequest } from "@/lib/supabase/request";

// Covers nobody picked yet are looked up after the answer is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

/** Series only group the books, so the page doesn't wait long for them: a late answer is there next time. */
const SERIES_WAIT_MS = 1000;

/**
 * GET /api/v1/authors/books?name=Ursula+K.+Le+Guin&key=OL31353A — what an author's page needs
 * beyond your own shelf: who they are and their bio, their books in your language, most read
 * first, each tagged like a book search result (on your shelf, read by friends) and with its
 * place in a series, the friends who read them, and whether they're a favorite of yours.
 * `key` is optional. `all=1` asks for up to 80 books; without it, 40, for the versions of the
 * iPhone app that list them in rows. Signed-in only. 503 search_unavailable when the catalog
 * isn't answering.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const params = new URL(request.url).searchParams;
  const name = (params.get("name") ?? "").trim().slice(0, 200);
  if (name.length < 2) return NextResponse.json({ error: "name_required" }, { status: 400 });
  const key = isOpenLibraryAuthorKey(params.get("key")) ? params.get("key") : null;
  if (!(await withinRateLimit(auth.supabase, "book_search"))) return rateLimited();

  const { supabase, userId } = auth;
  const lang = preferredLanguage(request.headers.get("accept-language"));
  const quietly = <T>(work: Promise<T>, fallback: T) =>
    work.catch((error) => {
      console.warn("Author page extra failed", error);
      return fallback;
    });
  try {
    const found = findAuthor(name, key);
    const [author, bio, friends, favorite, books] = await Promise.all([
      found,
      found.then((a) => bioOf(a?.openLibraryKey ?? key)),
      quietly(found.then((a) => friendsOfAuthor(supabase, userId, name, a ? [a.name] : [])), null),
      quietly(isFavoriteAuthor(supabase, userId, name), false),
      worksByAuthor(name, key, { limit: params.get("all") === "1" ? 80 : 40, lang }).then((works) =>
        withWhatWeKnow(supabase, userId, name, works, lang, { seriesWaitMs: SERIES_WAIT_MS }),
      ),
    ]);
    // Friends and favorites change from one visit to the next; the catalog half is cached where it's fetched.
    return NextResponse.json({ author, bio, books, friends, favorite }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    console.warn("Author books failed", error);
    return NextResponse.json({ error: "search_unavailable" }, { status: 503, headers: { "Cache-Control": "no-store" } });
  }
}

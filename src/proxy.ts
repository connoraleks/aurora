import { NextResponse, type NextRequest } from "next/server";
import { usernameFromPath } from "@/domain/public-page";
import { bookIdFromPath } from "@/lib/link-preview";
import { updateSession } from "@/lib/supabase/proxy";

// Reachable without signing in. API routes authenticate themselves (cookie or bearer token).
const PUBLIC_PREFIXES = [
  "/sign-in",
  "/auth/",
  "/join/",
  // A reader's public page and its picture (src/app/card).
  "/card/",
  // A shared book link, and the app card chats show for it (src/app/book-card).
  "/book-card/",
  // "Help me pick": friends vote from a link, account or not (src/app/pick).
  "/pick/",
  "/design",
  "/api/",
  "/.well-known/",
  "/privacy",
  "/terms",
  "/support",
  "/acknowledgements",
  // How to log Audible automatically: the link people send friends.
  "/audible",
  // The program for a member's own computer, its download, and what it asks us.
  "/at-home",
  "/third-party-notices.txt",
  // Installing the site on an Android home screen (src/app/manifest.ts).
  "/manifest.webmanifest",
];

function isPublic(pathname: string) {
  return pathname === "/" || PUBLIC_PREFIXES.some((prefix) => pathname.startsWith(prefix));
}

export async function proxy(request: NextRequest) {
  const { response, userId } = await updateSession(request);
  const { pathname, search } = request.nextUrl;

  // Signed out, a reader's address shows their public page, or says it isn't open, and a book's
  // address shows the book and how to join. The address bar keeps /people/<name>, the one printed
  // on their library card, and /books/<id>, the one sent with a shared quote.
  const person = usernameFromPath(pathname);
  const book = bookIdFromPath(pathname);
  if (!userId && (person || book) && (request.method === "GET" || request.method === "HEAD")) {
    const url = request.nextUrl.clone();
    url.pathname = person ? `/card/${person}` : `/book-card/${book}`;
    const page = NextResponse.rewrite(url, { request });
    response.cookies.getAll().forEach((cookie) => page.cookies.set(cookie));
    return page;
  }

  if (!userId && !isPublic(pathname)) {
    const url = request.nextUrl.clone();
    url.pathname = "/sign-in";
    url.search = `?next=${encodeURIComponent(pathname + search)}`;
    return NextResponse.redirect(url);
  }

  // Only page loads: the sign-in form's own actions (verify code, set a password) POST to
  // /sign-in while already signed in, and redirecting those sent them through /home mid-flight.
  if (userId && request.method === "GET" && (pathname === "/" || pathname === "/sign-in")) {
    const url = request.nextUrl.clone();
    url.pathname = "/home";
    url.search = "";
    return NextResponse.redirect(url);
  }

  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico|mp4|webm)$).*)"],
};

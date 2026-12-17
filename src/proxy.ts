import { NextResponse, type NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/proxy";

// Reachable without signing in. API routes authenticate themselves (cookie or bearer token).
const PUBLIC_PREFIXES = [
  "/sign-in",
  "/auth/",
  "/join/",
  "/design",
  "/api/",
  "/.well-known/",
  "/privacy",
  "/terms",
  "/support",
  "/acknowledgements",
  // How to log Audible automatically: the link people send friends.
  "/audible",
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

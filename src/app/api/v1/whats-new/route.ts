import { NextResponse } from "next/server";
import { releasesFor } from "@/domain/whats-new";
import { releasesForAndroid } from "@/domain/whats-new-android";
import { WHATS_NEW } from "@/domain/whats-new-list";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/whats-new?platform=ios (or android, or web) — the "What's new" list (newest release
 * first) for that platform, plus `joinedAt` (when the signed-in reader finished signing up; null when signed
 * out) so the app can skip updates from before they joined. The apps read this, so
 * the text can change without an update from their store.
 */
export async function GET(request: Request) {
  const platform = new URL(request.url).searchParams.get("platform");
  const auth = await authenticateRequest(request);
  let joinedAt: string | null = null;
  if (auth) {
    const { data } = await auth.supabase.from("profiles").select("onboarded_at").eq("id", auth.userId).maybeSingle();
    const onboarded = data?.onboarded_at as string | null | undefined;
    // Plain ISO 8601 (milliseconds, Z) so the app's date parser always reads it.
    joinedAt = onboarded ? new Date(onboarded).toISOString() : null;
  }
  return NextResponse.json(
    { releases: platform === "android" ? releasesForAndroid(WHATS_NEW) : releasesFor(platform === "web" ? "web" : "ios", WHATS_NEW), joinedAt },
    { headers: { "Cache-Control": "private, no-store" } },
  );
}

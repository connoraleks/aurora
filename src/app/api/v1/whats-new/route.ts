import { NextResponse } from "next/server";
import { releasesFor, type WhatsNewPlatform } from "@/domain/whats-new";
import { WHATS_NEW } from "@/domain/whats-new-list";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/whats-new?platform=ios — the "What's new" list (newest release first) for that
 * platform, plus `joinedAt` (when the signed-in reader finished signing up; null when signed
 * out) so the app can skip updates from before they joined. The iPhone app reads this, so
 * the text can change without an App Store update.
 */
export async function GET(request: Request) {
  const platform: WhatsNewPlatform = new URL(request.url).searchParams.get("platform") === "web" ? "web" : "ios";
  const auth = await authenticateRequest(request);
  let joinedAt: string | null = null;
  if (auth) {
    const { data } = await auth.supabase.from("profiles").select("onboarded_at").eq("id", auth.userId).maybeSingle();
    const onboarded = data?.onboarded_at as string | null | undefined;
    // Plain ISO 8601 (milliseconds, Z) so the app's date parser always reads it.
    joinedAt = onboarded ? new Date(onboarded).toISOString() : null;
  }
  return NextResponse.json(
    { releases: releasesFor(platform, WHATS_NEW), joinedAt },
    { headers: { "Cache-Control": "private, no-store" } },
  );
}

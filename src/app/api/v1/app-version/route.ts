import { NextResponse } from "next/server";
import { versionInfoFrom } from "@/domain/app-update";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * GET /api/v1/app-version — the newest iPhone version (App Store and TestFlight), the newest
 * Android one and the commit the live website was built from, so the apps and open browser tabs
 * can say "there's a newer version", plus which parts of the iPhone app are switched on (`features`). Public and the same
 * for everyone, so the CDN keeps it for a minute: phones and tabs asking on every launch cost the
 * database one read a minute at most. See src/domain/app-update.ts.
 */
export const dynamic = "force-dynamic";

export async function GET() {
  let state: unknown = null;
  const admin = createAdminClient();
  if (admin) {
    // Only `state` (versions already announced) leaves this function, never the settings' keys.
    const { data } = await admin.rpc("store_updates_settings");
    state = (data as { state?: unknown } | null)?.state ?? null;
  }
  return NextResponse.json(versionInfoFrom(state, process.env.VERCEL_GIT_COMMIT_SHA), {
    headers: { "Cache-Control": "public, max-age=0, s-maxage=60" },
  });
}

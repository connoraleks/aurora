import { NextResponse } from "next/server";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/me — the signed-in user's profile and clubs.
 * Works with the web session cookie or `Authorization: Bearer <access token>` (native apps).
 * Most native reads can go straight to Supabase with the same token; /api/v1 is for
 * logic that shouldn't live in each client.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const [profile, clubs] = await Promise.all([
    auth.supabase.from("profiles").select("id, username, display_name, avatar_url, onboarded_at").eq("id", auth.userId).single(),
    auth.supabase.from("club_memberships").select("role, club:clubs(id, name)").eq("user_id", auth.userId),
  ]);
  if (profile.error) return NextResponse.json({ error: "profile_not_found" }, { status: 404 });

  return NextResponse.json(
    { profile: profile.data, clubs: clubs.data ?? [], auth: auth.via },
    { headers: { "Cache-Control": "private, no-store" } },
  );
}

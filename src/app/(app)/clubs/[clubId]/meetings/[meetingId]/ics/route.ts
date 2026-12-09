import { buildIcs } from "@/domain/meetings";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /clubs/:clubId/meetings/:meetingId/ics — the meeting as an .ics file.
 * Club membership is enforced by RLS on `meetings` (the old app only checked sign-in).
 */
export async function GET(request: Request, ctx: RouteContext<"/clubs/[clubId]/meetings/[meetingId]/ics">) {
  const { clubId, meetingId } = await ctx.params;
  const auth = await authenticateRequest(request);
  if (!auth) return new Response("Sign in first.", { status: 401 });

  const { data: m } = await auth.supabase
    .from("meetings")
    .select("id, title, starts_at, ends_at, location, video_url, notes, updated_at, club:clubs(name)")
    .eq("id", meetingId)
    .eq("club_id", clubId)
    .maybeSingle();
  if (!m) return new Response("Not found.", { status: 404 });

  const pageUrl = new URL(`/clubs/${clubId}/meetings/${meetingId}`, request.url).toString();
  const ics = buildIcs({
    id: m.id,
    title: m.title,
    startsAt: m.starts_at,
    endsAt: m.ends_at,
    location: m.location,
    videoUrl: m.video_url,
    notes: m.notes,
    clubName: (m.club as unknown as { name: string } | null)?.name ?? "Book club",
    url: pageUrl,
    updatedAt: m.updated_at,
  });
  const filename = m.title.replace(/[^\w\- ]+/g, "").trim().replace(/\s+/g, "-").slice(0, 60) || "meeting";
  return new Response(ics, {
    headers: {
      "Content-Type": "text/calendar; charset=utf-8",
      "Content-Disposition": `attachment; filename="${filename}.ics"`,
      "Cache-Control": "private, no-store",
    },
  });
}

import { NextResponse } from "next/server";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/me/export — everything Book Worms stores about the signed-in reader, as JSON.
 * Cookie or bearer token. Every query runs under RLS as the reader, filtered to their own rows.
 */
export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { supabase, userId } = auth;

  const [
    profile, settings, shelf, collections, goals, measureGoals, friendships, clubs, comments, rsvps, ballots, pollVotes, cheers, quotes,
    page, topBooks, guestbook, tastes, dismissals, picks, blocks, reactions, achievements, stacks, imports, reports, notifications, devices, lastActive, streakFixes,
  ] = await Promise.all([
    supabase.from("profiles").select("*").eq("id", userId).single(),
    supabase.from("user_settings").select("*").eq("user_id", userId).maybeSingle(),
    supabase.from("user_books").select("*, book:books(title, authors, isbn13)").eq("user_id", userId),
    supabase.from("collections").select("name, description, position, created_at, books:collection_books(user_book_id, added_at)").eq("user_id", userId),
    supabase.from("reading_goals").select("year, books").eq("user_id", userId),
    // A year's goal in pages or hours (one goal a year: a year is in one list or the other).
    supabase.from("reading_measure_goals").select("year, unit, target").eq("user_id", userId),
    supabase.from("friendships").select("status, created_at, requester_id, addressee_id").or(`requester_id.eq.${userId},addressee_id.eq.${userId}`),
    supabase.from("club_memberships").select("role, joined_at, club:clubs(name)").eq("user_id", userId),
    supabase.from("comments").select("body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, club_id, book_id").eq("author_id", userId),
    supabase.from("meeting_rsvps").select("*").eq("user_id", userId),
    supabase.from("round_ballots").select("*").eq("user_id", userId),
    supabase.from("poll_votes").select("*").eq("user_id", userId),
    supabase.from("cheers").select("progress_event_id, emoji, created_at").eq("from_user", userId),
    supabase
      .from("quotes")
      .select("body, note, percent, place_label, visibility, pinned_at, source, created_at, updated_at, book:books(title, authors, isbn13)")
      .eq("user_id", userId)
      .order("created_at")
      .limit(10_000),
    // Your page: status line, look, theme book, Top 8, and guestbook notes written by or to you.
    supabase.from("profile_pages").select("*").eq("user_id", userId).maybeSingle(),
    supabase.from("top_books").select("position, book:books(title, authors, isbn13)").eq("user_id", userId).order("position"),
    supabase
      .from("guestbook_entries")
      .select("profile_id, author_id, body, created_at")
      .or(`profile_id.eq.${userId},author_id.eq.${userId}`)
      .order("created_at")
      .limit(10_000),
    // Discover: what you told it, what you turned down, and the current "Picked for you" list.
    supabase.from("reader_tastes").select("*").eq("user_id", userId).maybeSingle(),
    supabase.from("discovery_dismissals").select("*").eq("user_id", userId).limit(10_000),
    supabase.from("reader_picks").select("picks, basis, made_at").eq("user_id", userId).maybeSingle(),
    supabase.from("blocks").select("blocked_id, created_at").eq("blocker_id", userId),
    supabase.from("comment_reactions").select("comment_id, kind, created_at").eq("user_id", userId).limit(10_000),
    supabase.from("user_achievements").select("key, level, earned_at").eq("user_id", userId),
    supabase.from("book_stacks").select("name, created_at").eq("user_id", userId),
    supabase.from("imports").select("source, file_name, total_rows, added, merged, created_at, finished_at, undone_at").eq("user_id", userId),
    supabase.from("reports").select("subject_type, reason, details, status, created_at").eq("reporter_id", userId),
    supabase
      .from("notifications")
      .select("kind, data, created_at, read_at")
      .eq("user_id", userId)
      .order("created_at", { ascending: false })
      .limit(1000),
    // The push token itself is left out: it is only useful to Apple.
    supabase.from("push_devices").select("platform, environment, app_version, created_at, updated_at").eq("user_id", userId),
    supabase.from("user_last_active").select("active_at").eq("user_id", userId).maybeSingle(),
    // Days you marked as read to keep a streak going (they add no pages).
    supabase.from("streak_fixes").select("day, created_at").eq("user_id", userId).order("day"),
  ]);
  // Progress is paged: the Data API caps a response at 1000 rows.
  const events: unknown[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await supabase
      .from("progress_events")
      .select("*")
      .eq("user_id", userId)
      .order("created_at")
      .range(from, from + 999);
    if (error || !data?.length) break;
    events.push(...data);
    if (data.length < 1000) break;
  }

  const body = {
    exported_at: new Date().toISOString(),
    note:
      "Book files are never stored on Book Worms, so none are included. Photos you uploaded are linked from your profile and shelf entries. Feedback you sent us isn't in this file; email us for a copy.",
    profile: profile.data,
    settings: settings.data,
    shelf: shelf.data ?? [],
    shelves: collections.data ?? [],
    progress_events: events,
    reading_goals: [
      ...(goals.data ?? []),
      ...((measureGoals.data ?? []) as { year: number; unit: string; target: number }[]).map((g) => ({ year: g.year, [g.unit]: g.target })),
    ],
    friendships: friendships.data ?? [],
    clubs: clubs.data ?? [],
    comments: comments.data ?? [],
    meeting_rsvps: rsvps.data ?? [],
    round_ballots: ballots.data ?? [],
    poll_votes: pollVotes.data ?? [],
    cheers_given: cheers.data ?? [],
    quotes: quotes.data ?? [],
    page: page.data,
    top_books: topBooks.data ?? [],
    guestbook: guestbook.data ?? [],
    discover: { tastes: tastes.data, turned_down: dismissals.data ?? [], picked_for_you: picks.data },
    blocks: blocks.data ?? [],
    comment_reactions: reactions.data ?? [],
    achievements: achievements.data ?? [],
    stacks: stacks.data ?? [],
    imports: imports.data ?? [],
    reports_sent: reports.data ?? [],
    notifications: notifications.data ?? [],
    push_devices: devices.data ?? [],
    last_active: lastActive.data?.active_at ?? null,
    streak_fixes: streakFixes.data ?? [],
  };

  const date = new Date().toISOString().slice(0, 10);
  return new NextResponse(JSON.stringify(body, null, 2), {
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Content-Disposition": `attachment; filename="book-worms-${date}.json"`,
      "Cache-Control": "private, no-store",
    },
  });
}

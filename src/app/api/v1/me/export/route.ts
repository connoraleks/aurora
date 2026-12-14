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

  const [profile, settings, shelf, collections, goals, friendships, clubs, comments, rsvps, ballots, pollVotes, cheers, quotes] = await Promise.all([
    supabase.from("profiles").select("*").eq("id", userId).single(),
    supabase.from("user_settings").select("*").eq("user_id", userId).maybeSingle(),
    supabase.from("user_books").select("*, book:books(title, authors, isbn13)").eq("user_id", userId),
    supabase.from("collections").select("name, description, position, created_at, books:collection_books(user_book_id, added_at)").eq("user_id", userId),
    supabase.from("reading_goals").select("year, books").eq("user_id", userId),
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
    note: "Book files are never stored on Book Worms, so none are included.",
    profile: profile.data,
    settings: settings.data,
    shelf: shelf.data ?? [],
    shelves: collections.data ?? [],
    progress_events: events,
    reading_goals: goals.data ?? [],
    friendships: friendships.data ?? [],
    clubs: clubs.data ?? [],
    comments: comments.data ?? [],
    meeting_rsvps: rsvps.data ?? [],
    round_ballots: ballots.data ?? [],
    poll_votes: pollVotes.data ?? [],
    cheers_given: cheers.data ?? [],
    quotes: quotes.data ?? [],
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

import { NextResponse } from "next/server";
import { authenticateRequest } from "@/lib/supabase/request";

/**
 * GET /api/v1/me/export — everything Book Worms stores about the signed-in reader, as JSON.
 * Cookie or bearer token. Every query runs under RLS as the reader, filtered to their own rows.
 */
const FRIEND_NOTE_COLUMNS = "id, kind, percent, body, created_at, reached_at, outcome, book:books(title, authors, isbn13)";

const LOAN_COLUMNS = "user_book_id, owner_id, borrower_id, status, message, asked_at, answered_at, due_on, asked_back_at, ask_back_note, returned_at";
/** One place for each book file, 20,000 at most (20270328000100_reading_places.sql). */
const MAX_PLACES = 20_000;

/** Messages you wrote, paged like the rest; far more than anyone has written. */
const MAX_MESSAGES = 200_000;

/** The account holds 100,000 marks at most (20270305000300_annotations.sql). */
const MAX_MARKS = 100_000;

export async function GET(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { supabase, userId } = auth;

  const [
    profile, settings, shelf, collections, goals, measureGoals, friendships, clubs, clubLibraries, comments, rsvps, ballots, pollVotes, cheers, quotes,
    page, topBooks, guestbook, reviewReplies, shelfReplies, shelfSuggestions, tastes, dismissals, picks, blocks, reactions, achievements, stacks, imports, reports, notifications, devices, lastActive, streakFixes,
    notesReceived, notesSentRows, notesSentList, buddyReads, duels, tags, timer, finishGoals, shelfGoals, paceGoal, chats, messageReactions, passages, passageReactions, lending, loans,
    sharedFiles, filesOpen, fileRequests,
  ] = await Promise.all([
    supabase.from("profiles").select("*").eq("id", userId).single(),
    supabase.from("user_settings").select("*").eq("user_id", userId).maybeSingle(),
    supabase.from("user_books").select("*, book:books(title, authors, isbn13)").eq("user_id", userId),
    supabase.from("collections").select("id, name, description, position, visibility, numbered, shared_at, copied_from, created_at, books:collection_books(user_book_id, note, suggested_by, added_at)").eq("user_id", userId),
    supabase.from("reading_goals").select("year, books").eq("user_id", userId),
    // A year's goal in pages or hours (one goal a year: a year is in one list or the other).
    supabase.from("reading_measure_goals").select("year, unit, target").eq("user_id", userId),
    supabase.from("friendships").select("status, created_at, requester_id, addressee_id").or(`requester_id.eq.${userId},addressee_id.eq.${userId}`),
    supabase.from("club_memberships").select("role, joined_at, club:clubs(name)").eq("user_id", userId),
    // Free books you put on your clubs' libraries.
    supabase.from("club_library_books").select("created_at, club:clubs(name), book:books(title, authors, isbn13)").eq("added_by", userId).limit(10_000),
    supabase.from("comments").select("body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, club_id, book_id, passage_id").eq("author_id", userId),
    supabase.from("meeting_rsvps").select("*").eq("user_id", userId),
    supabase.from("round_ballots").select("*").eq("user_id", userId),
    supabase.from("poll_votes").select("*").eq("user_id", userId),
    supabase.from("cheers").select("progress_event_id, user_achievement_id, user_book_id, collection_id, emoji, created_at").eq("from_user", userId),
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
    // Replies under reviews: the ones you wrote and the ones under your own reviews.
    supabase
      .from("review_replies")
      .select("user_book_id, reviewer_id, author_id, body, created_at")
      .or(`reviewer_id.eq.${userId},author_id.eq.${userId}`)
      .order("created_at")
      .limit(10_000),
    // Replies under shared shelves: the ones you wrote and the ones under your own shelves.
    supabase
      .from("shelf_replies")
      .select("collection_id, owner_id, author_id, body, created_at")
      .or(`owner_id.eq.${userId},author_id.eq.${userId}`)
      .order("created_at")
      .limit(10_000),
    // Books suggested for a shelf: the ones you suggested and the ones friends suggested for yours.
    supabase
      .from("shelf_suggestions")
      .select("collection_id, owner_id, from_user, book_id, note, status, created_at, decided_at")
      .or(`owner_id.eq.${userId},from_user.eq.${userId}`)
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
    // Notes between you and friends about a book. To you: recommendations, and notes at spots
    // you've reached (one you haven't reached yet isn't yours to read, here either).
    supabase.from("friend_notes").select(`${FRIEND_NOTE_COLUMNS}, author_id`).eq("recipient_id", userId).order("created_at").limit(1000),
    // From you: the rows the table hands over, and the list the app shows (which also holds
    // notes to a friend whose library you can no longer see).
    supabase.from("friend_notes").select(`${FRIEND_NOTE_COLUMNS}, recipient_id`).eq("author_id", userId).order("created_at").limit(1000),
    supabase.rpc("sent_friend_notes"),
    supabase
      .from("buddy_read_members")
      .select("status, role, created_at, responded_at, buddy_read:buddy_reads(created_at, starts_on, ends_on, ended_at, book:books(title, authors, isbn13))")
      .eq("user_id", userId),
    // Every duel you were in, however old, less how far a friend got in a book they keep private.
    supabase.rpc("my_duel_history"),
    supabase.from("book_tags").select("tag, user_book_id, created_at").eq("user_id", userId).limit(10_000),
    supabase.from("reading_timers").select("user_book_id, started_at, paused_at, paused_seconds").eq("user_id", userId).maybeSingle(),
    // Books you want to finish by a date.
    supabase.from("finish_goals").select("user_book_id, finish_by, remind, set_on, from_percent").eq("user_id", userId),
    // Shelves you want to read.
    supabase.from("shelf_goals").select("collection_id, finish_by, created_at").eq("user_id", userId),
    // Your goal to read a little more a day.
    supabase.from("pace_goals").select("unit, from_amount, target, ends_on, created_at").eq("user_id", userId).maybeSingle(),
    // Your own side of each chat: whether you muted it, and when you last read it.
    supabase.from("conversation_state").select("conversation_id, last_read_at, muted").eq("user_id", userId).limit(10_000),
    supabase.from("message_reactions").select("message_id, kind, created_at").eq("user_id", userId).limit(10_000),
    // Spots in a club's book you were the first to mark, and your emoji on any of them.
    supabase.from("passages").select("id, club_book_id, kind, quote, label, from_percent, anchor_percent, created_at").eq("created_by", userId).limit(10_000),
    supabase.from("passage_reactions").select("passage_id, kind, created_at").eq("user_id", userId).limit(10_000),
    // Paper books you'd lend, and every loan or request you were on either side of.
    supabase.from("lendable_books").select("user_book_id, remind_days, note, kept_at, created_at").eq("user_id", userId).limit(10_000),
    supabase.from("book_loans").select(LOAN_COLUMNS).or(`owner_id.eq.${userId},borrower_id.eq.${userId}`).order("asked_at").limit(10_000),
    // The books your clubs may borrow from your iCloud, the ones of theirs you have open or offline, and what you asked for.
    supabase.from("shared_files").select("format, copies, created_at, book:books(title, authors, isbn13)").eq("owner_id", userId).limit(10_000),
    supabase.from("file_readers").select("file_id, opened_at, seen_at, offline_until").eq("reader_id", userId).limit(10_000),
    supabase.from("file_requests").select("file_id, days, status, asked_at, answered_at").eq("reader_id", userId).order("asked_at").limit(10_000),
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
  // Time the app measured while you read or listened, and speeds your Audible screenshots showed.
  const measures: unknown[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await supabase
      .from("reading_measures")
      .select("event_id, listening, percent, seconds, speed")
      .eq("user_id", userId)
      .order("event_id")
      .range(from, from + 999);
    if (error || !data?.length) break;
    measures.push(...data);
    if (data.length < 1000) break;
  }
  // Highlights, notes, bookmarks and saved words from the iPhone reader, paged the same way.
  // Ones you removed are left out: only an empty marker of them is kept, for your other devices.
  const marks: unknown[] = [];
  for (let from = 0; from < MAX_MARKS; from += 1000) {
    const { data, error } = await supabase
      .from("annotations")
      .select("kind, book_title, chapter_title, chapter_index, char_offset, length, color, excerpt, note, context, created_at, updated_at, book:books(title, authors, isbn13)")
      .eq("user_id", userId)
      .is("deleted_at", null)
      .order("created_at")
      .order("id")
      .range(from, from + 999);
    if (error || !data?.length) break;
    marks.push(...data);
    if (data.length < 1000) break;
  }

  // Your exact place in each ebook and comic file, from the iPhone reader.
  const places: unknown[] = [];
  for (let from = 0; from < MAX_PLACES; from += 1000) {
    const { data, error } = await supabase
      .from("reading_places")
      .select("book_key, chapter_index, char_offset, href, page, percent, updated_at")
      .eq("user_id", userId)
      .order("book_key")
      .range(from, from + 999);
    if (error || !data?.length) break;
    places.push(...data);
    if (data.length < 1000) break;
  }

  // Messages you wrote, in club chats and to friends. What others wrote to you is theirs.
  const messages: unknown[] = [];
  for (let from = 0; from < MAX_MESSAGES; from += 1000) {
    const { data, error } = await supabase
      .from("messages")
      .select("id, conversation_id, body, reply_to, percent, created_at, edited_at, deleted_at, book:books(title, authors, isbn13)")
      .eq("author_id", userId)
      .order("created_at")
      .order("id")
      .range(from, from + 999);
    if (error || !data?.length) break;
    messages.push(...data);
    if (data.length < 1000) break;
  }

  const body = {
    exported_at: new Date().toISOString(),
    note:
      "Book files are never stored on Book Worms, so none are included. Photos you uploaded are linked from your profile and shelf entries. Feedback you sent us isn't in this file; email us for a copy. Messages other people sent you aren't in it either: they're theirs.",
    profile: profile.data,
    settings: settings.data,
    shelf: shelf.data ?? [],
    shelves: collections.data ?? [],
    progress_events: events,
    reading_measures: measures,
    reading_goals: [
      ...(goals.data ?? []),
      ...((measureGoals.data ?? []) as { year: number; unit: string; target: number }[]).map((g) => ({ year: g.year, [g.unit]: g.target })),
    ],
    friendships: friendships.data ?? [],
    clubs: clubs.data ?? [],
    club_library_books: clubLibraries.data ?? [],
    comments: comments.data ?? [],
    meeting_rsvps: rsvps.data ?? [],
    round_ballots: ballots.data ?? [],
    poll_votes: pollVotes.data ?? [],
    cheers_given: cheers.data ?? [],
    quotes: quotes.data ?? [],
    page: page.data,
    top_books: topBooks.data ?? [],
    guestbook: guestbook.data ?? [],
    review_replies: reviewReplies.data ?? [],
    shelf_replies: shelfReplies.data ?? [],
    shelf_suggestions: shelfSuggestions.data ?? [],
    discover: { tastes: tastes.data, turned_down: dismissals.data ?? [], picked_for_you: picks.data },
    blocks: blocks.data ?? [],
    comment_reactions: reactions.data ?? [],
    passages: passages.data ?? [],
    passage_reactions: passageReactions.data ?? [],
    achievements: achievements.data ?? [],
    stacks: stacks.data ?? [],
    imports: imports.data ?? [],
    reports_sent: reports.data ?? [],
    notifications: notifications.data ?? [],
    push_devices: devices.data ?? [],
    last_active: lastActive.data?.active_at ?? null,
    streak_fixes: streakFixes.data ?? [],
    reader_marks: marks,
    reader_places: places,
    friend_notes: {
      received: notesReceived.data ?? [],
      sent: mergeSentNotes(notesSentRows.data, notesSentList.data),
    },
    buddy_reads: buddyReads.data ?? [],
    duels: duels.data ?? [],
    lending_shelf: { copies: lending.data ?? [], loans: loans.data ?? [] },
    book_files: { shared: sharedFiles.data ?? [], borrowed: filesOpen.data ?? [], asked: fileRequests.data ?? [] },
    book_tags: tags.data ?? [],
    reading_timer: timer.data ?? null,
    finish_goals: finishGoals.data ?? [],
    shelf_goals: shelfGoals.data ?? [],
    pace_goal: paceGoal.data ?? null,
    messages_sent: messages,
    message_reactions: messageReactions.data ?? [],
    chats: chats.data ?? [],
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

/**
 * Notes you sent, once each: the table's rows first, then any the app's own list has that
 * the table no longer hands over.
 */
function mergeSentNotes(rows: unknown, list: unknown): unknown[] {
  const out: unknown[] = Array.isArray(rows) ? [...rows] : [];
  const seen = new Set(out.map((r) => (r as { id?: unknown }).id));
  for (const note of Array.isArray(list) ? list : []) {
    const id = (note as { id?: unknown } | null)?.id;
    if (typeof id !== "string" || seen.has(id)) continue;
    const n = note as Record<string, unknown>;
    const book = (n.book ?? null) as { title?: unknown; authors?: unknown } | null;
    out.push({
      id,
      kind: n.kind ?? null,
      percent: n.percent ?? null,
      body: n.body ?? null,
      created_at: n.created_at ?? null,
      reached_at: n.reached_at ?? null,
      outcome: n.outcome ?? null,
      recipient_id: (n.recipient as { id?: unknown } | null)?.id ?? null,
      book: book ? { title: book.title ?? null, authors: book.authors ?? [] } : null,
    });
  }
  return out;
}

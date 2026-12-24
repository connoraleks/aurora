import "server-only";
import { cache } from "react";
import {
  parseBuddyRead,
  parseBuddyReads,
  parseFriendNote,
  parseWaitingNote,
  type BuddyRead,
  type FriendNote,
  type WaitingNote,
} from "@/domain/friend-notes";
import type { ScheduleChapter } from "@/domain/buddy-schedule";
import { getBookChapters } from "@/lib/data";
import { SHOWN_COVER } from "@/lib/shown-book";
import { createClient, getViewer } from "@/lib/supabase/server";

const NOTE_COLUMNS = `id, kind, percent, body, created_at, reached_at, outcome, author:profiles!friend_notes_author_id_fkey(id, username, display_name, avatar_url), recipient:profiles!friend_notes_recipient_id_fkey(id, username, display_name, avatar_url), book:books(id, title, authors, ${SHOWN_COVER})`;

const notes = (rows: unknown[] | null): FriendNote[] => (rows ?? []).map(parseFriendNote).filter((n): n is FriendNote => !!n);
const waiting = (rows: unknown[] | null): WaitingNote[] => (rows ?? []).map(parseWaitingNote).filter((n): n is WaitingNote => !!n);

/** What friends have sent the viewer about one book, what the viewer sent, and what's still waiting. */
export interface BookFriendNotes {
  /** Recommendations and reached notes from friends, newest first. */
  received: FriendNote[];
  sent: FriendNote[];
  waiting: WaitingNote[];
  /** Running buddy reads of this book the viewer is in or invited to. */
  buddyReads: BuddyRead[];
}

const EMPTY: BookFriendNotes = { received: [], sent: [], waiting: [], buddyReads: [] };

/**
 * Everything between the viewer and their friends about one book. RLS only sends notes the
 * viewer may read: recommendations to them and notes at spots they've reached. What they
 * sent comes from sent_friend_notes(), which says what became of a note only while that
 * friend's reading is the viewer's to see.
 */
export const getBookFriendNotes = cache(async (bookId: string): Promise<BookFriendNotes> => {
  const viewer = await getViewer();
  if (!viewer) return EMPTY;
  const supabase = await createClient();
  const [rows, mine, wait, reads] = await Promise.all([
    supabase.from("friend_notes").select(NOTE_COLUMNS).eq("book_id", bookId).order("created_at", { ascending: false }).limit(100),
    supabase.rpc("sent_friend_notes", { p_book: bookId }),
    supabase.rpc("waiting_notes", { p_book: bookId }),
    supabase.rpc("my_buddy_reads"),
  ]);
  // Before the migration is live: nothing to show.
  if (rows.error) return EMPTY;
  const all = notes(rows.data);
  return {
    received: all.filter((n) => n.recipient?.id === viewer.id && n.outcome !== "dismissed"),
    // Before the migration is live: the rows the table still hands over.
    sent: mine.error || !Array.isArray(mine.data) ? all.filter((n) => n.author?.id === viewer.id) : notes(mine.data),
    waiting: waiting(wait.data as unknown[] | null),
    buddyReads: parseBuddyReads(reads.data).filter((r) => r.book.id === bookId),
  };
});

/** The Friends tab's "From friends": open recommendations, notes waiting, and buddy reads. */
export interface FriendInbox {
  recommendations: FriendNote[];
  /** Notes the viewer reached in the last two weeks. */
  reached: FriendNote[];
  waiting: WaitingNote[];
  buddyReads: BuddyRead[];
}

export async function getFriendInbox(): Promise<FriendInbox> {
  const viewer = await getViewer();
  const empty: FriendInbox = { recommendations: [], reached: [], waiting: [], buddyReads: [] };
  if (!viewer) return empty;
  const supabase = await createClient();
  const since = new Date(Date.now() - 14 * 86_400_000).toISOString();
  const [recs, reached, wait, reads] = await Promise.all([
    supabase.from("friend_notes").select(NOTE_COLUMNS).eq("recipient_id", viewer.id).eq("kind", "recommend").is("outcome", null).order("created_at", { ascending: false }).limit(30),
    supabase.from("friend_notes").select(NOTE_COLUMNS).eq("recipient_id", viewer.id).eq("kind", "spot").gte("reached_at", since).order("reached_at", { ascending: false }).limit(20),
    supabase.rpc("waiting_notes", { p_book: null }),
    supabase.rpc("my_buddy_reads"),
  ]);
  if (recs.error) return empty;
  return {
    recommendations: notes(recs.data),
    reached: notes(reached.data),
    waiting: waiting(wait.data as unknown[] | null),
    buddyReads: parseBuddyReads(reads.data),
  };
}

export async function getBuddyRead(id: string): Promise<BuddyRead | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("buddy_read", { p_id: id });
  if (error) return null;
  return parseBuddyRead(data);
}

/** What "Split it into weeks" works from: the book's chapters (any format's list) and page count. */
export async function getBuddyScheduleSource(bookId: string): Promise<{ chapters: ScheduleChapter[]; pageCount: number | null }> {
  const supabase = await createClient();
  const [chapters, { data: book }] = await Promise.all([
    getBookChapters(bookId).catch(() => null),
    supabase.from("books").select("page_count").eq("id", bookId).maybeSingle(),
  ]);
  return {
    chapters: (chapters?.chapters ?? []).map((c) => ({ title: c.title, endPercent: c.endPercent })),
    pageCount: typeof book?.page_count === "number" && book.page_count > 0 ? book.page_count : null,
  };
}

/**
 * People whose ratings and reviews of this book the viewer shouldn't see yet: everyone in a
 * running buddy read of it with the viewer, until the viewer finishes. (book_people() hides
 * their ratings the same way; this covers the reviews the book page reads directly.)
 */
export async function buddiesHidingReviews(bookId: string, finished: boolean): Promise<Set<string>> {
  if (finished) return new Set();
  const viewer = await getViewer();
  if (!viewer) return new Set();
  const supabase = await createClient();
  const { data } = await supabase.rpc("my_buddy_reads");
  const ids = parseBuddyReads(data)
    .filter((r) => r.book.id === bookId && r.my_status === "joined" && (r.members.find((m) => m.id === viewer.id)?.percent ?? 0) < 100)
    .flatMap((r) => r.members.filter((m) => m.status === "joined" && m.id !== viewer.id).map((m) => m.id));
  return new Set(ids);
}

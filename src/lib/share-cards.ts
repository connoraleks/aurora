import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { parseBookplate, type Bookplate } from "@/domain/bookplate";
import { monthWrapData, monthWrapSummary, wrapMonthEnd, wrapMonths, type MonthWrapData, type MonthWrapSummary } from "@/domain/month-wrap";
import { parsePortrait } from "@/domain/reader-portrait";
import {
  LIBRARY_CARD_COVERS,
  portraitCardData,
  streakCardData,
  yearCardData,
  type ClubPickCardData,
  type FinishedCardData,
  type LibraryCardData,
  type PortraitCardData,
  type StreakCardData,
  type YearCardData,
  type YearShelfRow,
} from "@/domain/share-card";
import { dayKey, streaks } from "@/domain/stats";
import { loadClubLook } from "@/lib/club-look";
import { loadPrivateBookIds } from "@/lib/private-books";
import { loadDayMap, loadFixedDays, streakDays } from "@/lib/stats";

/**
 * What each reading-moment picture shows, read as the signed-in reader (RLS decides what they
 * may see: their own shelf, clubs they belong to). Null when there's nothing to draw: a book
 * not finished, no streak, a club book they can't see, a year or month with nothing in it, a reader
 * with fewer than three books behind a portrait.
 */

type Format = FinishedCardData["format"];
type BookRef = { title: string; authors: string[] | null; cover_url: string | null; page_count: number | null; comic_kind: string | null };

export async function loadFinishedCard(supabase: SupabaseClient, userId: string, bookId: string): Promise<FinishedCardData | null> {
  const { data, error } = await supabase
    .from("user_books")
    .select("status, format, total_pages, total_seconds, started_on, finished_on, rating, cover_url, book:books!inner(title, authors, cover_url, page_count, comic_kind)")
    .eq("user_id", userId)
    .eq("book_id", bookId)
    .maybeSingle();
  if (error) throw error;
  type Row = {
    status: string;
    format: Format;
    total_pages: number | null;
    total_seconds: number | null;
    started_on: string | null;
    finished_on: string | null;
    rating: number | null;
    cover_url: string | null;
    book: BookRef;
  };
  const row = data as unknown as Row | null;
  if (!row || row.status !== "finished") return null;
  // A private book is never on a picture.
  if ((await loadPrivateBookIds(supabase, userId)).has(bookId)) return null;
  const isIssue = row.book.comic_kind === "issue";

  let bookOfYear: number | null = null;
  if (row.finished_on && !isIssue) {
    const year = row.finished_on.slice(0, 4);
    const { data: done, error: countError } = await supabase
      .from("user_books")
      .select("finished_on, book:books!inner(comic_kind)")
      .eq("user_id", userId)
      .eq("status", "finished")
      .gte("finished_on", `${year}-01-01`)
      .lte("finished_on", row.finished_on);
    if (countError) throw countError;
    // Books finished the same day all count as up to that day: the picture says "Book 12", not "Book 11".
    bookOfYear = ((done ?? []) as unknown as { book: { comic_kind: string | null } }[]).filter((r) => r.book?.comic_kind !== "issue").length || null;
  }

  return {
    title: row.book.title,
    author: row.book.authors?.[0] ?? null,
    coverUrl: row.cover_url ?? row.book.cover_url,
    format: row.format,
    startedOn: row.started_on,
    finishedOn: row.finished_on,
    rating: row.rating,
    pages: row.total_pages ?? row.book.page_count,
    seconds: row.total_seconds,
    bookOfYear,
    isIssue,
  };
}

export async function loadStreakCard(supabase: SupabaseClient, userId: string, timeZone: string, now = new Date()): Promise<StreakCardData | null> {
  const [days, fixed] = await Promise.all([loadDayMap(supabase, userId, timeZone), loadFixedDays(supabase, userId)]);
  const today = dayKey(now, timeZone);
  return streakCardData(days, streaks(streakDays(days, fixed), today), today, fixed);
}

export async function loadClubPickCard(supabase: SupabaseClient, clubBookId: string, now = new Date()): Promise<ClubPickCardData | null> {
  const { data, error } = await supabase
    .from("club_books")
    .select("id, club_id, status, finish_by, cover_url, club:clubs!inner(name), book:books!inner(title, authors, cover_url, page_count, comic_kind)")
    .eq("id", clubBookId)
    .maybeSingle();
  if (error) throw error;
  type Row = {
    id: string;
    club_id: string;
    status: ClubPickCardData["status"];
    finish_by: string | null;
    cover_url: string | null;
    club: { name: string };
    book: BookRef;
  };
  const row = data as unknown as Row | null;
  if (!row) return null;

  const [membersRes, look, meetingsRes] = await Promise.all([
    supabase.from("club_memberships").select("user_id", { count: "exact", head: true }).eq("club_id", row.club_id),
    loadClubLook(supabase, row.club_id),
    row.status === "finished"
      ? Promise.resolve({ data: [], error: null })
      : supabase
          .from("meetings")
          .select("starts_at, timezone, club_book_id")
          .eq("club_id", row.club_id)
          .gte("starts_at", now.toISOString())
          .order("starts_at", { ascending: true })
          .limit(5),
  ]);
  if (meetingsRes.error) throw meetingsRes.error;
  // The next meeting about this book, or one about no book in particular.
  const meetings = (meetingsRes.data ?? []) as { starts_at: string; timezone: string; club_book_id: string | null }[];
  const meeting = meetings.find((m) => m.club_book_id === row.id) ?? meetings.find((m) => m.club_book_id == null) ?? null;

  return {
    clubName: row.club.name,
    status: row.status,
    title: row.book.title,
    author: row.book.authors?.[0] ?? null,
    coverUrl: row.cover_url ?? row.book.cover_url,
    finishBy: row.finish_by,
    members: membersRes.count ?? 0,
    meeting: meeting ? { startsAt: meeting.starts_at, timeZone: meeting.timezone } : null,
    look,
  };
}

/** Finished copies with a finish date in a range, newest first: what the year and month pictures count. */
async function loadFinishedRows(supabase: SupabaseClient, userId: string, from: string, to: string): Promise<YearShelfRow[]> {
  const hidden = await loadPrivateBookIds(supabase, userId);
  const { data, error } = await supabase
    .from("user_books")
    .select("book_id, status, format, total_pages, total_seconds, finished_on, rating, cover_url, book:books!inner(title, authors, cover_url, page_count, comic_kind)")
    .eq("user_id", userId)
    .eq("status", "finished")
    .gte("finished_on", from)
    .lte("finished_on", to)
    .order("finished_on", { ascending: false })
    .limit(1000);
  if (error) throw error;
  type Row = {
    book_id: string;
    status: string;
    format: Format;
    total_pages: number | null;
    total_seconds: number | null;
    finished_on: string | null;
    rating: number | null;
    cover_url: string | null;
    book: BookRef;
  };
  return ((data ?? []) as unknown as Row[]).map((r) => ({
    title: r.book.title,
    hidden: hidden.has(r.book_id),
    coverUrl: r.cover_url ?? r.book.cover_url,
    status: r.status,
    format: r.format,
    finishedOn: r.finished_on,
    rating: r.rating,
    pages: r.total_pages ?? r.book.page_count,
    seconds: r.total_seconds,
    isIssue: r.book.comic_kind === "issue",
  }));
}

export async function loadYearCard(supabase: SupabaseClient, userId: string, year: number): Promise<YearCardData | null> {
  return yearCardData(await loadFinishedRows(supabase, userId, `${year}-01-01`, `${year}-12-31`), year);
}

/** One month for the monthly wrap: the books finished in it and what was logged on its days (in `timeZone`). */
export async function loadMonthCard(supabase: SupabaseClient, userId: string, month: string, timeZone: string): Promise<MonthWrapData | null> {
  const [rows, days, fixed] = await Promise.all([
    loadFinishedRows(supabase, userId, `${month}-01`, wrapMonthEnd(month)),
    loadDayMap(supabase, userId, timeZone),
    loadFixedDays(supabase, userId),
  ]);
  return monthWrapData(rows, days, month, fixed);
}

/**
 * The months a wrap can be made for (this month and the eleven before it, newest first), each
 * with what its numbers would say. Months with nothing in them are left out.
 */
export async function loadMonthWraps(supabase: SupabaseClient, userId: string, timeZone: string, now = new Date()): Promise<MonthWrapSummary[]> {
  const months = wrapMonths(dayKey(now, timeZone));
  const [rows, days, fixed] = await Promise.all([
    loadFinishedRows(supabase, userId, `${months[months.length - 1]}-01`, wrapMonthEnd(months[0])),
    loadDayMap(supabase, userId, timeZone),
    loadFixedDays(supabase, userId),
  ]);
  return months.flatMap((month) => {
    const data = monthWrapData(rows, days, month, fixed);
    return data ? [monthWrapSummary(data)] : [];
  });
}

/** The reader's own portrait: the same numbers and words as the panel on their profile. */
export async function loadPortraitCard(supabase: SupabaseClient, userId: string, timeZone: string): Promise<PortraitCardData | null> {
  const { data, error } = await supabase.rpc("reader_portrait", { p_user: userId, p_tz: timeZone });
  if (error) throw error;
  return portraitCardData(parsePortrait(data));
}

/**
 * The reader's own library card: their name and handle, the year they joined, how many books
 * they've finished, their portrait's headline and their Top 8's covers. The portrait and the
 * Top 8 are extras: either can be missing (or fail to load) and the card is still made.
 */
export async function loadLibraryCard(supabase: SupabaseClient, userId: string, timeZone: string): Promise<LibraryCardData | null> {
  const [profile, finished, top, portrait, hidden] = await Promise.all([
    supabase.from("profiles").select("username, display_name, created_at").eq("id", userId).maybeSingle(),
    // The same count the Reading panel on their page shows.
    supabase.rpc("reader_summary", { p_user: userId, p_tz: timeZone }).maybeSingle<{ books_all_time: number | null }>(),
    supabase.from("top_books").select("position, book:books(id, title, cover_url)").eq("user_id", userId).order("position"),
    loadPortraitCard(supabase, userId, timeZone).catch(() => null),
    loadPrivateBookIds(supabase, userId),
  ]);
  if (profile.error) throw profile.error;
  const me = profile.data as { username: string; display_name: string; created_at: string } | null;
  if (!me) return null;
  const books = ((top.data ?? []) as unknown as { book: { id: string; title: string; cover_url: string | null } | null }[])
    // A private book stays off the picture, even from their own Top 8.
    .flatMap((row) => (row.book && !hidden.has(row.book.id) ? [row.book] : []))
    .slice(0, LIBRARY_CARD_COVERS);
  // The art they chose for their own copy wins, as it does on their page.
  const own = new Map<string, string>();
  if (books.length) {
    const copies = await supabase.from("user_books").select("book_id, cover_url").eq("user_id", userId).in("book_id", books.map((b) => b.id));
    for (const copy of (copies.data ?? []) as { book_id: string; cover_url: string | null }[]) {
      if (copy.cover_url) own.set(copy.book_id, copy.cover_url);
    }
  }
  return {
    name: me.display_name,
    username: me.username,
    since: new Date(me.created_at).getUTCFullYear(),
    headline: portrait?.headline ?? null,
    books: Number(finished.data?.books_all_time ?? 0) || 0,
    favorites: books.map((b) => ({ title: b.title, coverUrl: own.get(b.id) ?? b.cover_url })),
  };
}

/**
 * The reader's own bookplate, to stamp on their picture; null when they haven't made one
 * (or before that migration is live). Never holds a picture up.
 */
export async function loadCardBookplate(supabase: SupabaseClient, userId: string): Promise<Bookplate | null> {
  try {
    const { data, error } = await supabase.from("profiles").select("bookplate").eq("id", userId).maybeSingle();
    if (error) return null;
    return parseBookplate((data as { bookplate?: unknown } | null)?.bookplate);
  } catch {
    return null;
  }
}

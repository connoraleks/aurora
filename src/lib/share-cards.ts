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
} from "@/domain/share-card";
import { genreOf } from "@/domain/genres";
import {
  STACK_BOOKS,
  TOP_SHELF_BOOKS,
  bookmarkCardData,
  stackCardData,
  stackRows,
  topShelfCardData,
  type BookmarkCardData,
  type CopyDay,
  type FinishedCopy,
  type StackCardData,
  type TopShelfCardData,
} from "@/domain/reading-pictures";
import { yearColorData, type ColorCopy, type YearColorData } from "@/domain/year-color";
import { dailyActivity, dayKey, streaks, type StatEvent } from "@/domain/stats";
import { CHECKOUT_LINES, checkoutCardData, type CheckoutCardData } from "@/domain/checkout-card";
import { CLUB_FINISH_MIN_RATINGS, type ClubFinishCardData } from "@/domain/club-finish";
import { matchedBooks, readingMatchData, type RatedCopy, type ReadingMatchData } from "@/domain/reading-match";
import { loadClubLook } from "@/lib/club-look";
import type { PageTheme } from "@/domain/profile-space";
import { clubShowingCard, type ClubShowingCardData } from "@/domain/club-showing";
import { loadClubShowing } from "@/lib/club-showing";
import { clubCard, type ClubCardData } from "@/domain/club-room";
import { loadClubRoom } from "@/lib/club-room";
import { pickVoteCard, type PickVoteCardData } from "@/domain/pick-vote";
import { loadMyPickVote } from "@/lib/pick-vote";
import { loadPrivateBookIds } from "@/lib/private-books";
import { readPageTheme } from "@/lib/profile-space";
import { fallbackPalette, type SpinePalette } from "@/domain/spines";
import { fillPalettes, lookUpPalettes, paletteUrls } from "@/lib/spine-colors";
import { loadDayMap, loadEvents, loadFixedDays, streakDays, toStatEvents, type EventRow } from "@/lib/stats";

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
    .select("status, format, total_pages, total_seconds, started_on, finished_on, rating, book:shown_book!inner(title, authors, cover_url, page_count, comic_kind)")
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
    coverUrl: row.book.cover_url,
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
    .select("id, club_id, status, finish_by, club:clubs!inner(name), book:shown_book!inner(title, authors, cover_url, page_count, comic_kind)")
    .eq("id", clubBookId)
    .maybeSingle();
  if (error) throw error;
  type Row = {
    id: string;
    club_id: string;
    status: ClubPickCardData["status"];
    finish_by: string | null;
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
    coverUrl: row.book.cover_url,
    finishBy: row.finish_by,
    members: membersRes.count ?? 0,
    meeting: meeting ? { startsAt: meeting.starts_at, timeZone: meeting.timezone } : null,
    look,
  };
}

/**
 * A book the club finished, with the ratings the reader can see (RLS leaves out readers who
 * keep theirs from the club, private copies and blocks). Null for a book not finished or one
 * with too few ratings to compare.
 */
export async function loadClubFinishCard(supabase: SupabaseClient, userId: string, clubBookId: string): Promise<ClubFinishCardData | null> {
  const { data, error } = await supabase
    .from("club_books")
    .select("club_id, book_id, club:clubs!inner(name), book:shown_book!inner(title, authors, cover_url)")
    .eq("id", clubBookId)
    .eq("status", "finished")
    .maybeSingle();
  if (error) throw error;
  type Row = { club_id: string; book_id: string; club: { name: string }; book: Pick<BookRef, "title" | "authors" | "cover_url"> };
  const row = data as unknown as Row | null;
  if (!row) return null;

  const [members, look, nextRes, hidden] = await Promise.all([
    supabase.from("club_memberships").select("user_id").eq("club_id", row.club_id),
    loadClubLook(supabase, row.club_id),
    supabase.from("club_books").select("status, book:books!inner(title)").eq("club_id", row.club_id).in("status", ["current", "upcoming"]).order("created_at", { ascending: true }),
    loadPrivateBookIds(supabase, userId),
  ]);
  if (members.error) throw members.error;
  const ids = (members.data as { user_id: string }[]).map((m) => m.user_id).filter((id) => id !== userId || !hidden.has(row.book_id));
  const rated = await supabase.from("user_books").select("rating").eq("book_id", row.book_id).in("user_id", ids).not("rating", "is", null);
  if (rated.error) throw rated.error;
  const ratings = (rated.data as { rating: number }[]).map((r) => r.rating);
  if (ratings.length < CLUB_FINISH_MIN_RATINGS) return null;

  // What's next is an extra: the picture is made without it when it can't be read.
  const ahead = (nextRes.data ?? []) as unknown as { status: "current" | "upcoming"; book: { title: string } }[];
  const next = ahead.find((b) => b.status === "current") ?? ahead[0];
  return {
    clubName: row.club.name,
    title: row.book.title,
    author: row.book.authors?.[0] ?? null,
    coverUrl: row.book.cover_url,
    ratings,
    next: next ? { title: next.book.title, status: next.status } : null,
    look,
  };
}

/** Which finished copies a picture is made from. */
type FinishedPick =
  /** Finished between two days, newest first: what the year and month pictures count. */
  | { from: string; to: string }
  /** The latest ones with a finish date, newest first. */
  | { latest: number }
  /** The best rated, dated or not. */
  | { best: number };

/** The reader's finished copies, each as it's shown to them: their cover, their page count, their genre. */
async function loadFinishedRows(supabase: SupabaseClient, userId: string, pick: FinishedPick): Promise<FinishedCopy[]> {
  let finished = supabase
    .from("user_books")
    .select("book_id, status, format, total_pages, total_seconds, finished_on, rating, own_genre, book:shown_book!inner(title, authors, cover_url, page_count, comic_kind, subjects)")
    .eq("user_id", userId)
    .eq("status", "finished");
  const newest = { ascending: false, nullsFirst: false };
  if ("from" in pick) finished = finished.gte("finished_on", pick.from).lte("finished_on", pick.to);
  else if ("latest" in pick) finished = finished.not("finished_on", "is", null);
  else finished = finished.not("rating", "is", null).order("rating", newest);
  const limit = "from" in pick ? 1000 : "latest" in pick ? pick.latest : pick.best;
  const [hidden, { data, error }] = await Promise.all([loadPrivateBookIds(supabase, userId), finished.order("finished_on", newest).limit(limit)]);
  if (error) throw error;
  type Row = {
    book_id: string;
    status: string;
    format: Format;
    total_pages: number | null;
    total_seconds: number | null;
    finished_on: string | null;
    rating: number | null;
    own_genre: string | null;
    book: BookRef & { subjects: string[] | null };
  };
  return ((data ?? []) as unknown as Row[]).map((r) => ({
    bookId: r.book_id,
    title: r.book.title,
    author: r.book.authors?.[0] ?? null,
    genre: genreOf({ genre: r.own_genre, book: r.book }),
    hidden: hidden.has(r.book_id),
    coverUrl: r.book.cover_url,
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
  return yearCardData(await loadFinishedRows(supabase, userId, { from: `${year}-01-01`, to: `${year}-12-31` }), year);
}

/** One month for the monthly wrap: the books finished in it and what was logged on its days (in `timeZone`). */
export async function loadMonthCard(supabase: SupabaseClient, userId: string, month: string, timeZone: string): Promise<MonthWrapData | null> {
  const [rows, days, fixed] = await Promise.all([
    loadFinishedRows(supabase, userId, { from: `${month}-01`, to: wrapMonthEnd(month) }),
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
    loadFinishedRows(supabase, userId, { from: `${months[months.length - 1]}-01`, to: wrapMonthEnd(months[0]) }),
    loadDayMap(supabase, userId, timeZone),
    loadFixedDays(supabase, userId),
  ]);
  return months.flatMap((month) => {
    const data = monthWrapData(rows, days, month, fixed);
    return data ? [monthWrapSummary(data)] : [];
  });
}

// Private books and comic issues are left off after the read, so a few more are asked for than are drawn.
const SPARE = 60;

/**
 * The reader's latest finishes as a stack of spines, in the colors kept for their covers. A cover
 * whose colors aren't known yet is read now: a picture is saved and posted, so it can't wait for
 * the next visit as a bookcase does.
 */
export async function loadStackCard(supabase: SupabaseClient, userId: string, most = STACK_BOOKS): Promise<StackCardData | null> {
  const rows = stackRows(await loadFinishedRows(supabase, userId, { latest: most + SPARE }), most);
  if (!rows.length) return null;
  return stackCardData(rows, await loadPicturePalettes(supabase, rows.map((r) => r.coverUrl)), most);
}

/** The back of the reader's library card: their latest finishes, and who holds the card. */
export async function loadCheckoutCard(supabase: SupabaseClient, userId: string, timeZone: string): Promise<CheckoutCardData | null> {
  const [rows, books, profile] = await Promise.all([
    loadFinishedRows(supabase, userId, { latest: CHECKOUT_LINES.tall + SPARE }),
    loadBooksFinished(supabase, userId, timeZone),
    supabase.from("profiles").select("username, display_name").eq("id", userId).maybeSingle(),
  ]);
  if (profile.error) throw profile.error;
  const me = profile.data as { username: string; display_name: string } | null;
  return me && checkoutCardData(rows, { name: me.display_name, username: me.username, books });
}

/** The colors kept for these covers, reading up to `limit` that aren't known yet. */
async function loadPicturePalettes(supabase: SupabaseClient, covers: (string | null)[], limit?: number): Promise<Record<string, SpinePalette>> {
  const { palettes, missing } = await lookUpPalettes(supabase, paletteUrls(covers));
  const read = missing.length ? await fillPalettes(missing, limit).catch(() => ({})) : {};
  return { ...palettes, ...read };
}

/** The reader's best-rated books, out of all they've finished. */
export async function loadTopShelfCard(supabase: SupabaseClient, userId: string, timeZone: string): Promise<TopShelfCardData | null> {
  const [rows, finished] = await Promise.all([loadFinishedRows(supabase, userId, { best: TOP_SHELF_BOOKS + SPARE }), loadBooksFinished(supabase, userId, timeZone)]);
  return topShelfCardData(rows, finished);
}

/** Books finished, all time: the same count the Reading panel on their page shows. 0 when it can't be read. */
async function loadBooksFinished(supabase: SupabaseClient, userId: string, timeZone: string): Promise<number> {
  const { data } = await supabase.rpc("reader_summary", { p_user: userId, p_tz: timeZone }).maybeSingle<{ books_all_time: number | null }>();
  return Number(data?.books_all_time ?? 0) || 0;
}

/**
 * What the reader read today (their day, in `timeZone`), and the book most of it was in. The
 * amount is the Today ring's; how far each book moved comes from its own log by the same rules
 * (dailyActivity), so the two can't disagree.
 */
export async function loadBookmarkCard(supabase: SupabaseClient, userId: string, timeZone: string, now = new Date()): Promise<BookmarkCardData | null> {
  const today = dayKey(now, timeZone);
  const [days, recent, hidden] = await Promise.all([
    loadDayMap(supabase, userId, timeZone),
    supabase
      .from("progress_events")
      .select("user_book_id, created_at")
      .eq("user_id", userId)
      // No day is longer than 25 hours; the days themselves are told apart below.
      .gte("created_at", new Date(now.getTime() - 25 * 3_600_000).toISOString())
      .order("created_at", { ascending: false })
      .limit(500),
    loadPrivateBookIds(supabase, userId),
  ]);
  if (recent.error) throw recent.error;
  const ids = [...new Set(((recent.data ?? []) as { user_book_id: string; created_at: string }[]).filter((e) => dayKey(e.created_at, timeZone) === today).map((e) => e.user_book_id))].slice(0, 10);
  const copies = await Promise.all(ids.map((id) => loadCopyDay(supabase, id, today, timeZone, hidden)));
  return bookmarkCardData(days.get(today), copies.flatMap((c) => (c ? [c] : [])));
}

/** One copy's day, from its own log. Null when it moved nowhere today. */
async function loadCopyDay(supabase: SupabaseClient, id: string, today: string, timeZone: string, hidden: ReadonlySet<string>): Promise<CopyDay | null> {
  const [[row], log] = await Promise.all([
    loadCopies(supabase, [id]),
    supabase.from("progress_events").select("user_book_id, format, percent, source, created_at").eq("user_book_id", id).order("created_at", { ascending: false }).limit(1000),
  ]);
  if (log.error) throw log.error;
  if (!row) return null;
  const events = toStatEvents((log.data ?? []) as EventRow[]);
  const day = copyDays(row, events, timeZone).get(today);
  if (!day || day.percent <= 0) return null;
  return {
    title: row.book.title,
    coverUrl: row.book.cover_url,
    hidden: hidden.has(row.book_id),
    day,
    to: Math.max(...events.filter((e) => dayKey(e.createdAt, timeZone) === today).map((e) => e.percent)),
  };
}

/** One of the reader's copies, as the pictures made from its log need it. */
interface CopyRow {
  id: string;
  book_id: string;
  status: string;
  total_pages: number | null;
  total_seconds: number | null;
  started_on: string | null;
  finished_on: string | null;
  book: BookRef;
}
const COPY_COLUMNS = "id, book_id, status, total_pages, total_seconds, started_on, finished_on, book:shown_book!inner(title, authors, cover_url, page_count, comic_kind)";
/** Ids asked for at once, so the address stays a sensible length. */
const COPIES_AT_ONCE = 100;

async function loadCopies(supabase: SupabaseClient, ids: readonly string[]): Promise<CopyRow[]> {
  const chunks: string[][] = [];
  for (let i = 0; i < ids.length; i += COPIES_AT_ONCE) chunks.push(ids.slice(i, i + COPIES_AT_ONCE));
  const results = await Promise.all(chunks.map((chunk) => supabase.from("user_books").select(COPY_COLUMNS).in("id", chunk)));
  return results.flatMap(({ data, error }) => {
    if (error) throw error;
    return (data ?? []) as unknown as CopyRow[];
  });
}

/** What was read of one copy each day, from its own log. */
const copyDays = (row: CopyRow, events: readonly StatEvent[], timeZone: string) =>
  dailyActivity(events, new Map([[row.id, { pages: row.total_pages ?? row.book.page_count, seconds: row.total_seconds }]]), timeZone);

/** Covers read for a year in color when their colors aren't known yet; the rest wear a cloth color this once. */
const YEAR_COLOR_COVERS = 60;

/** A year as a square for every day, in the color of the book read (src/domain/year-color.ts says which). */
export async function loadYearColorCard(supabase: SupabaseClient, userId: string, year: number, timeZone: string, now = new Date()): Promise<YearColorData | null> {
  const [events, over, hidden] = await Promise.all([
    loadEvents(supabase, userId),
    // Books that ended in the year or later (one begun in December ends in the next year).
    supabase.from("user_books").select(COPY_COLUMNS).eq("user_id", userId).in("status", ["finished", "did_not_finish"]).gte("finished_on", `${year}-01-01`).order("finished_on").limit(1000),
    loadPrivateBookIds(supabase, userId),
  ]);
  if (over.error) throw over.error;
  const ended = (over.data ?? []) as unknown as CopyRow[];

  // The whole log of every book with an entry that year: how far a day moved it depends on where it was before.
  const logs = Map.groupBy(toStatEvents(events), (e) => e.userBookId);
  const known = new Set(ended.map((row) => row.id));
  const inYear = [...logs].filter(([id, log]) => !known.has(id) && log.some((e) => dayKey(e.createdAt, timeZone).startsWith(`${year}-`))).map(([id]) => id);
  const rows = [...ended, ...(await loadCopies(supabase, inYear))];

  const shown = rows.filter((row) => !hidden.has(row.book_id));
  const palettes = await loadPicturePalettes(supabase, shown.map((row) => row.book.cover_url), YEAR_COLOR_COVERS);
  return yearColorData({
    year,
    today: dayKey(now, timeZone),
    copies: rows.map(
      (row): ColorCopy => ({
        title: row.book.title,
        palette: palettes[row.book.cover_url ?? ""] ?? fallbackPalette(row.book.title),
        hidden: hidden.has(row.book_id),
        days: copyDays(row, logs.get(row.id) ?? [], timeZone),
        startedOn: row.started_on,
        finishedOn: row.status === "finished" || row.status === "did_not_finish" ? row.finished_on : null,
      }),
    ),
    books: ended.filter((row) => row.status === "finished" && row.finished_on!.startsWith(`${year}-`) && row.book.comic_kind !== "issue").length,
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
    loadBooksFinished(supabase, userId, timeZone),
    // The art they chose for their own copy, as on their page: shown_book answers that.
    supabase.from("top_books").select("position, book:shown_book(id, title, cover_url)").eq("user_id", userId).order("position"),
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
  return {
    name: me.display_name,
    username: me.username,
    since: new Date(me.created_at).getUTCFullYear(),
    headline: portrait?.headline ?? null,
    books: finished,
    favorites: books.map((b) => ({ title: b.title, coverUrl: b.cover_url })),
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

/**
 * The theme on the reader's own page, for their library card; null when it can't be read, which
 * leaves the card in the app's own look. "Use these colors across the app" doesn't matter here:
 * the card is a picture of their page, which wears the theme either way.
 */
export async function loadCardTheme(supabase: SupabaseClient, userId: string): Promise<PageTheme | null> {
  return (await readPageTheme(supabase, userId).catch(() => null))?.theme ?? null;
}

/** Rows the database hands over at once. */
const PAGE = 1000;

/** Everything a reader has rated, as far as the one asking may see it (RLS). */
async function loadRatedCopies(supabase: SupabaseClient, userId: string, hidden: ReadonlySet<string>): Promise<RatedCopy[]> {
  type Row = { book_id: string; rating: number; book: Pick<BookRef, "title" | "authors" | "cover_url" | "comic_kind"> & { open_library_id: string | null } };
  const rows: Row[] = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await supabase
      .from("user_books")
      .select("book_id, rating, book:shown_book!inner(title, authors, cover_url, comic_kind, open_library_id)")
      .eq("user_id", userId)
      .not("rating", "is", null)
      .order("id")
      .range(from, from + PAGE - 1);
    if (error) throw error;
    rows.push(...((data ?? []) as unknown as Row[]));
    if (!data || data.length < PAGE) break;
  }
  return rows.map((r) => ({
    bookId: r.book_id,
    openLibraryId: r.book.open_library_id,
    title: r.book.title,
    authors: r.book.authors ?? [],
    coverUrl: r.book.cover_url,
    rating: r.rating,
    isIssue: r.book.comic_kind === "issue",
    hidden: hidden.has(r.book_id),
  }));
}

/**
 * How well the reader's ratings match a friend's. Null for anyone who isn't their friend, and
 * until there are enough books both have rated. RLS decides which of the friend's ratings
 * there are: none when they keep their reading to themselves, never a private book's.
 */
export async function loadReadingMatchCard(supabase: SupabaseClient, userId: string, friendId: string): Promise<ReadingMatchData | null> {
  const friendship = await supabase
    .from("friendships")
    .select("id")
    .eq("status", "accepted")
    .or(`and(requester_id.eq.${userId},addressee_id.eq.${friendId}),and(requester_id.eq.${friendId},addressee_id.eq.${userId})`)
    .maybeSingle();
  if (friendship.error) throw friendship.error;
  if (!friendship.data) return null;
  const [hidden, people] = await Promise.all([loadPrivateBookIds(supabase, userId), supabase.from("profiles").select("id, display_name").in("id", [userId, friendId])]);
  if (people.error) throw people.error;
  const name = (id: string) => (people.data as { id: string; display_name: string }[]).find((p) => p.id === id)?.display_name;
  const [me, friend] = [name(userId), name(friendId)];
  if (!me || !friend) return null;
  const [mine, theirs] = await Promise.all([loadRatedCopies(supabase, userId, hidden), loadRatedCopies(supabase, friendId, new Set())]);
  return readingMatchData({ me, friend }, matchedBooks(mine, theirs));
}

/** The reader's latest vote on what to read next, when it still has books to choose from. */
export async function loadPickVoteCard(supabase: SupabaseClient): Promise<PickVoteCardData | null> {
  const { vote } = await loadMyPickVote(supabase);
  return vote && pickVoteCard(vote);
}

/** Null for someone who may not share the club's vote, as well as when there are no books in it. */
export async function loadClubShowingCard(supabase: SupabaseClient, clubId: string): Promise<ClubShowingCardData | null> {
  const [showing, look, { data: club }] = await Promise.all([
    loadClubShowing(supabase, clubId),
    loadClubLook(supabase, clubId),
    supabase.from("clubs").select("name").eq("id", clubId).maybeSingle<{ name: string }>(),
  ]);
  return club && showing?.canShare ? clubShowingCard(club.name, look, showing) : null;
}

/** A club's card, for its members. The numbers and books are the ones on its page, as this member sees them. */
export async function loadClubCard(supabase: SupabaseClient, clubId: string, timeZone: string): Promise<ClubCardData | null> {
  const [room, look, { data: club }, { count }] = await Promise.all([
    loadClubRoom(supabase, clubId, timeZone),
    loadClubLook(supabase, clubId),
    supabase.from("clubs").select("name").eq("id", clubId).maybeSingle<{ name: string }>(),
    supabase.from("club_memberships").select("user_id", { count: "exact", head: true }).eq("club_id", clubId),
  ]);
  return club && room ? clubCard(club.name, look, count ?? 0, room, dayKey(new Date(), timeZone), timeZone) : null;
}

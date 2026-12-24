import type { CollectsProgress, ComicKind } from "@/domain/comics";
import "server-only";

import { cache } from "react";
import { mergeChapters, type Chapter, type ChapterLists } from "@/domain/chapters";
import { DEFAULT_SETTINGS, SETTINGS_COLUMNS, type UserSettings } from "@/domain/settings";
import { normalizeSettings } from "@/domain/settings-schema";
import type { BoardEntry } from "@/domain/achievements";
import { type BoardRow, type RaceRow, rankBoard } from "@/domain/race";
import type { ClubCard } from "@/domain/club-cards";
import type { DiscussionNews } from "@/domain/discussion";
import { seriesKey } from "@/domain/discovery";
import { withTitleSeries, type MissingBook, type TitleSeries } from "@/domain/series-shelf";
import { nameStacks } from "@/lib/stack-names";
import { parseProfileBookcase, type ProfileBookcase } from "@/domain/profile-bookcase";
import { parseShelfLook, type ShelfLook } from "@/domain/shelf-look";
import { parsePortrait, type ReaderPortrait } from "@/domain/reader-portrait";
import { parseBookplate, type Bookplate } from "@/domain/bookplate";
import type { ClubLook } from "@/domain/club-look";
import { loadClubLook } from "@/lib/club-look";
import { type Cheer, type CheerRow, isCheer, isReadingNow, PRESENCE_LOG_FRESH_SECONDS, type PresenceVia } from "@/domain/social";
import { collapseFriendActivity } from "@/domain/friend-feed";
import { collectsProgress } from "@/lib/comics";
import { friendStatuses } from "@/domain/friend-status";
import { isSuggestionReason, type SuggestionWhy } from "@/domain/friend-suggestions";
import { createClient, getViewer } from "@/lib/supabase/server";
import { loadYearGoal } from "@/lib/stats";
import type { GoalUnit } from "@/domain/stats";
import { getViewerTimeZone } from "@/lib/time-zone";

// Hand-written row shapes for what the UI reads today. Once a Supabase project exists,
// replace with generated types: `npm run db:types`.
export type ClubRole = "owner" | "admin" | "member";

export interface Profile {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  bio: string | null;
  filter_profanity: boolean;
  favorite_genres: string[];
  onboarded_at: string | null;
  created_at: string;
}

export interface ClubSummary {
  id: string;
  name: string;
  description: string | null;
  role: ClubRole;
  member_count: number;
}

export const getMyProfile = cache(async (): Promise<Profile | null> => {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("profiles")
    .select("id, username, display_name, avatar_url, bio, filter_profanity, favorite_genres, onboarded_at, created_at")
    .eq("id", viewer.id)
    .maybeSingle();
  // Surface real failures instead of treating them as "no profile": the app layout sends a
  // missing profile to /sign-in, which the proxy bounces straight back to /home.
  if (error) throw error;
  return data as Profile | null;
});

/** The reader's account settings, with defaults filled in when they've never saved any. */
export const getMySettings = cache(async (): Promise<UserSettings & { saved: boolean }> => {
  const viewer = await getViewer();
  if (!viewer) return { ...DEFAULT_SETTINGS, saved: false };
  const supabase = await createClient();
  const { data } = await supabase.from("user_settings").select(SETTINGS_COLUMNS).eq("user_id", viewer.id).maybeSingle();
  return { ...normalizeSettings(data), saved: !!data };
});

export async function getMyClubs(): Promise<ClubSummary[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("club_memberships")
    .select("role, clubs!inner(id, name, description, club_memberships(count))")
    .eq("user_id", viewer.id)
    .order("joined_at", { ascending: true });
  if (error) throw error;
  return (data ?? []).map((row) => {
    const club = row.clubs as unknown as {
      id: string;
      name: string;
      description: string | null;
      club_memberships: { count: number }[];
    };
    return {
      id: club.id,
      name: club.name,
      description: club.description,
      role: row.role as ClubRole,
      member_count: club.club_memberships[0]?.count ?? 0,
    };
  });
}

/** What each of the viewer's clubs is up to, for the cards on the Clubs list (keyed by club id). */
export async function getClubCards(): Promise<Map<string, ClubCard>> {
  const viewer = await getViewer();
  if (!viewer) return new Map();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("club_cards");
  if (error) throw error;
  const rows = (data ?? []) as {
    club_id: string;
    club_book_id: string | null;
    book_id: string | null;
    book_title: string | null;
    book_authors: string[] | null;
    cover_url: string | null;
    my_percent: number | string | null;
    average_percent: number | string | null;
    readers: number;
    new_comments: number;
    meeting_id: string | null;
    meeting_title: string | null;
    meeting_starts_at: string | null;
    meeting_timezone: string | null;
    round_id: string | null;
    round_status: "nominating" | "voting" | "closed" | null;
    nominations: number;
  }[];
  return new Map(
    rows.map((r) => [
      r.club_id,
      {
        clubId: r.club_id,
        clubBookId: r.club_book_id,
        bookId: r.book_id,
        bookTitle: r.book_title,
        bookAuthors: r.book_authors ?? [],
        coverUrl: r.cover_url,
        myPercent: r.my_percent == null ? null : Number(r.my_percent),
        averagePercent: r.average_percent == null ? null : Number(r.average_percent),
        readers: Number(r.readers ?? 0),
        newComments: Number(r.new_comments ?? 0),
        meeting:
          r.meeting_id && r.meeting_starts_at
            ? { id: r.meeting_id, title: r.meeting_title ?? "", startsAt: r.meeting_starts_at, timeZone: r.meeting_timezone ?? "UTC" }
            : null,
        round:
          r.round_id && (r.round_status === "nominating" || r.round_status === "voting")
            ? { id: r.round_id, status: r.round_status, nominations: Number(r.nominations ?? 0) }
            : null,
      },
    ]),
  );
}

export interface ClubDetail {
  id: string;
  name: string;
  description: string | null;
  /** The club's emblem and motto, when it has them. */
  look: ClubLook;
  myRole: ClubRole;
  members: { user_id: string; role: ClubRole; joined_at: string; profile: Pick<Profile, "username" | "display_name" | "avatar_url"> | null }[];
  invites: { id: string; code: string; role: ClubRole; expires_at: string; max_uses: number | null; use_count: number }[];
  meetings: {
    id: string;
    title: string;
    starts_at: string;
    timezone: string;
    location: string | null;
    rsvps: { user_id: string; response: "going" | "maybe" | "not_going" }[];
  }[];
  currentBooks: {
    id: string;
    status: "upcoming" | "current" | "finished";
    book_id: string;
    finish_by: string | null;
    book: { id: string; title: string; authors: string[]; cover_url: string | null };
  }[];
}

export async function getClub(clubId: string): Promise<ClubDetail | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();

  // All at once: RLS returns nothing to non-members, so there is no need to check first.
  const [{ data: club }, look, members, invites, meetings, books] = await Promise.all([
    supabase.from("clubs").select("id, name, description").eq("id", clubId).maybeSingle(),
    loadClubLook(supabase, clubId),
    supabase
      .from("club_memberships")
      .select("user_id, role, joined_at, profile:profiles(username, display_name, avatar_url)")
      .eq("club_id", clubId)
      .order("joined_at"),
    supabase
      .from("club_invites")
      .select("id, code, role, expires_at, max_uses, use_count")
      .eq("club_id", clubId)
      .is("revoked_at", null)
      .gt("expires_at", new Date().toISOString())
      .order("created_at", { ascending: false }),
    supabase
      .from("meetings")
      .select("id, title, starts_at, timezone, location, rsvps:meeting_rsvps(user_id, response)")
      .eq("club_id", clubId)
      .gte("starts_at", new Date(Date.now() - 6 * 3600_000).toISOString())
      .order("starts_at")
      .limit(3),
    supabase
      .from("club_books")
      .select("id, status, book_id, finish_by, cover_url, book:books(id, title, authors, cover_url)")
      .eq("club_id", clubId)
      .in("status", ["current", "upcoming"])
      .order("created_at", { ascending: false }),
  ]);

  if (!club) return null;
  const memberRows = (members.data ?? []) as unknown as ClubDetail["members"];
  const myRole = memberRows.find((m) => m.user_id === viewer.id)?.role;
  if (!myRole) return null;

  return {
    ...club,
    look,
    myRole,
    members: memberRows,
    // RLS returns invites only to admins; members get an empty list.
    invites: (invites.data ?? []) as ClubDetail["invites"],
    meetings: (meetings.data ?? []) as ClubDetail["meetings"],
    currentBooks: ((books.data ?? []) as unknown as (ClubDetail["currentBooks"][number] & { cover_url: string | null })[]).map(
      withClubCover,
    ),
  };
}

// ---------------------------------------------------------------------------
// Books, shelves and progress
// ---------------------------------------------------------------------------

export type ShelfStatus = "want_to_read" | "reading" | "finished" | "did_not_finish";
export type ReadingFormat = "physical" | "ebook" | "audiobook";

export interface BookRow {
  id: string;
  title: string;
  subtitle: string | null;
  authors: string[];
  cover_url: string | null;
  published_year: number | null;
  page_count: number | null;
  /** From a Hardcover import; see src/domain/series-shelf.ts for how series are worked out. */
  series_name?: string | null;
  series_position?: number | string | null;
  series_count?: number | null;
  hardcover_series_id?: string | number | null;
  /** Set on comics; only loaded for bookcases (to show only books or only comics). */
  comic_kind?: ComicKind | null;
  /** Genre slugs from the catalog, most fitting first; only loaded for bookcases. */
  subjects?: string[] | null;
  /** When the catalog was last asked for genres (null = never); only loaded for bookcases. */
  subjects_checked_at?: string | null;
}

export interface ShelfEntry {
  id: string;
  book_id: string;
  status: ShelfStatus;
  format: ReadingFormat | null;
  total_pages: number | null;
  total_seconds: number | null;
  progress_percent: number;
  spoiler_shield: boolean;
  started_on: string | null;
  finished_on: string | null;
  updated_at: string;
  /** 1–10, shown as half stars. */
  rating: number | null;
  review: string | null;
  review_has_spoilers: boolean;
  moods: string[];
  pace: "slow" | "medium" | "fast" | null;
  /** The reader's own cover art for their copy, or null for the book's cover. */
  cover_url: string | null;
  /** The reader's series fix for their copy: null = the book's, '' = not in a series. */
  series_name?: string | null;
  series_position?: number | null;
  /** The reader's own genre for their copy (a slug from src/domain/genres.ts), or null for the book's. */
  genre?: string | null;
  /** The series it's named after, when the catalog doesn't say (see withTitleSeries). */
  title_series?: TitleSeries | null;
  /** Your own place for it within its Library section (0 = not placed). */
  library_position?: number;
  /** Your own place for it on the one Read shelf of "Group by Status" (0 = not placed). */
  read_position?: number;
  /** The stack it's grouped into in your Library, if any. */
  stack_id?: string | null;
  /** Your own place for it inside its stack (0 = not placed). */
  stack_position?: number;
  /** When you were last in it (read in the app, logged, started); Home leads with the latest. Your own shelf only. */
  last_active_at?: string | null;
}

/** A club's finished books, newest first, so their discussions stay reachable from the club page. */
export async function getFinishedClubBooks(clubId: string, limit = 20): Promise<ClubDetail["currentBooks"]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("club_books")
    .select("id, status, book_id, finish_by, cover_url, book:books(id, title, authors, cover_url)")
    .eq("club_id", clubId)
    .eq("status", "finished")
    .order("created_at", { ascending: false })
    .limit(limit);
  return ((data ?? []) as unknown as (ClubDetail["currentBooks"][number] & { cover_url: string | null })[]).map(withClubCover);
}

/** Shows a club's cover art (club_books.cover_url) in place of the book's. */
function withClubCover<T extends { cover_url: string | null; book: { cover_url: string | null } | null }>(cb: T): T {
  return cb.cover_url && cb.book ? { ...cb, book: { ...cb.book, cover_url: cb.cover_url } } : cb;
}

/** Shows the reader's chosen cover art in place of the book's. */
function withOwnCover<T extends { cover_url: string | null; book: BookRow }>(entry: T): T {
  return entry.cover_url ? { ...entry, book: { ...entry.book, cover_url: entry.cover_url } } : entry;
}

/**
 * A progress log's own shelf row, for the cover art its reader chose. It rides along with
 * the log in the same query, not in a second one; RLS only returns shelves the viewer may see.
 */
const OWN_COPY_COVER = "copy:user_books!progress_events_user_book_id_fkey(cover_url)";
type OwnCopyCover = { copy?: { cover_url: string | null } | null };

/** Shows the reader's chosen cover art in place of the book's, and drops the shelf row. */
function withCopyCover<T extends OwnCopyCover & { book: { cover_url: string | null } | null }>({ copy, ...row }: T): Omit<T, "copy"> {
  return copy?.cover_url && row.book ? { ...row, book: { ...row.book, cover_url: copy.cover_url } } : row;
}

export interface ProgressEventRow {
  id: number;
  format: ReadingFormat;
  percent: number;
  page: number | null;
  position_seconds: number | null;
  chapter_label: string | null;
  note: string | null;
  source: string;
  created_at: string;
  /** Time read in this sitting (the reading timer, or typed in); missing before that migration. */
  minutes?: number | null;
}

const BOOK_COLUMNS =
  "id, title, subtitle, authors, cover_url, published_year, page_count, series_name, series_position, series_count, hardcover_series_id";

/** A bookcase's books also carry their comic kind (the Books / Comics filter) and genres (Group by Genre). */
const SHELF_BOOK_COLUMNS = `${BOOK_COLUMNS}, comic_kind, subjects, subjects_checked_at`;

/**
 * Books of the reader's series that are in the catalog but not in their library, by series
 * key, for the "+ Add" slots when sorting the Library by series.
 */
export async function getMySeriesGaps(shelf: { book: BookRow }[]): Promise<Record<string, MissingBook[]>> {
  const ids = [...new Set(shelf.map((e) => e.book.hardcover_series_id).filter((id) => id != null).map(String))];
  if (!ids.length) return {};
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("books")
    .select("id, title, cover_url, series_name, series_position")
    .in("hardcover_series_id", ids.slice(0, 200))
    .order("series_position", { ascending: true, nullsFirst: false })
    .limit(1000);
  if (error || !data) return {};
  const owned = new Set(shelf.map((e) => e.book.id));
  const gaps: Record<string, MissingBook[]> = {};
  for (const b of data) {
    if (owned.has(b.id as string) || !b.series_name) continue;
    const key = seriesKey(b.series_name as string);
    (gaps[key] ??= []).push({
      id: b.id as string,
      title: b.title as string,
      cover_url: (b.cover_url as string | null) ?? null,
      position: b.series_position == null ? null : Number(b.series_position),
    });
  }
  return gaps;
}
const SHELF_COLUMNS =
  "id, book_id, status, format, total_pages, total_seconds, progress_percent, spoiler_shield, started_on, finished_on, updated_at, rating, review, review_has_spoilers, moods, pace, cover_url";

/** The reader's own placement columns for a copy, read with the shelf row in one query. */
const SHELF_OWN_COLUMNS = "own_series_name, own_series_position, own_genre, library_position, stack_id, stack_position, last_active_at";

/**
 * A column list without own_genre, for the moment the site is live before the genre
 * migration (the query fails with 42703, "no such column").
 */
const withoutOwnGenre = (columns: string) => columns.replace(" own_genre,", "");
/** Your own Library only: your place for a book on the Read shelf of "Group by Status". */
const READ_ORDER_COLUMN = "read_position";
const NO_SUCH_COLUMN = "42703";

interface ShelfOwnColumns {
  own_series_name?: string | null;
  own_series_position?: number | string | null;
  own_genre?: string | null;
  library_position?: number | string | null;
  read_position?: number | string | null;
  stack_id?: string | null;
  stack_position?: number | string | null;
}

/**
 * Turns the raw own_* columns into the fields the app reads: the reader's series fix, their
 * genre for the copy, their place in the Library section and on the Read shelf (only when
 * placed) and their stack, with their place in it (only when stacked).
 */
function withOwnPlacement<T extends object>(
  row: T & ShelfOwnColumns,
): T & {
  series_name?: string | null;
  series_position?: number | null;
  genre?: string | null;
  library_position?: number;
  read_position?: number;
  stack_id?: string | null;
  stack_position?: number;
} {
  const { own_series_name, own_series_position, own_genre, library_position, read_position, stack_id, stack_position, ...rest } = row;
  return {
    ...(rest as T),
    ...(own_genre ? { genre: own_genre } : {}),
    ...(own_series_name != null
      ? { series_name: own_series_name, series_position: own_series_position == null ? null : Number(own_series_position) }
      : {}),
    ...(Number(library_position ?? 0) > 0 ? { library_position: Number(library_position) } : {}),
    ...(Number(read_position ?? 0) > 0 ? { read_position: Number(read_position) } : {}),
    ...(stack_id ? { stack_id } : {}),
    ...(stack_id && Number(stack_position ?? 0) > 0 ? { stack_position: Number(stack_position) } : {}),
  };
}

export const getMyShelf = cache(async (): Promise<(ShelfEntry & { book: BookRow })[]> => {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  // One round trip: the series fix, Library order and stack ride along with the row.
  const load = (own: string) =>
    supabase
      .from("user_books")
      .select(`${SHELF_COLUMNS}, ${own}, book:books!inner(${SHELF_BOOK_COLUMNS})`)
      .eq("user_id", viewer.id)
      .order("updated_at", { ascending: false });
  let { data, error } = await load(`${SHELF_OWN_COLUMNS}, ${READ_ORDER_COLUMN}`);
  // Before a new column exists (the site can go live a moment before its migration): the
  // shelf without read_position, then without own_genre too.
  if (error?.code === NO_SUCH_COLUMN) ({ data, error } = await load(SHELF_OWN_COLUMNS));
  if (error?.code === NO_SUCH_COLUMN) ({ data, error } = await load(withoutOwnGenre(SHELF_OWN_COLUMNS)));
  if (error) throw error;
  return withTitleSeries(
    ((data ?? []) as unknown as (ShelfEntry & ShelfOwnColumns & { book: BookRow })[]).map((row) =>
      withOwnPlacement(withOwnCover({ ...row, progress_percent: Number(row.progress_percent) })),
    ),
  );
});

/** Your stacks' names by id (books grouped like iPhone folders in your Library); see nameStacks. */
export async function getMyStacks(): Promise<Record<string, string>> {
  const viewer = await getViewer();
  if (!viewer) return {};
  return nameStacks(await createClient(), viewer.id);
}

/** A reader's own named shelf ("Favorites", "Cozy fantasy"). entryIds are user_books ids. */
export interface ShelfCollection {
  id: string;
  name: string;
  description: string | null;
  entryIds: string[];
}

/** Someone's custom shelves, in their order. RLS returns none when their shelf is hidden from the viewer. */
async function loadCollections(supabase: Awaited<ReturnType<typeof createClient>>, userId: string): Promise<ShelfCollection[]> {
  const { data, error } = await supabase
    .from("collections")
    .select("id, name, description, books:collection_books(user_book_id, added_at, position)")
    .eq("user_id", userId)
    .order("position")
    .order("created_at");
  // Before the migration is deployed the table doesn't exist; show no shelves rather than failing.
  if (error) return [];
  return (data ?? []).map((c) => ({
    id: c.id as string,
    name: c.name as string,
    description: (c.description as string | null) ?? null,
    // The reader's custom order; books added since they arranged it (position 0) first, newest first.
    entryIds: ((c.books ?? []) as { user_book_id: string; added_at: string; position: number | null }[])
      .sort((a, b) => (a.position ?? 0) - (b.position ?? 0) || b.added_at.localeCompare(a.added_at))
      .map((b) => b.user_book_id),
  }));
}

export async function getMyCollections(): Promise<ShelfCollection[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  return loadCollections(await createClient(), viewer.id);
}

export interface BookPage {
  book: BookRow;
  shelf: ShelfEntry | null;
  events: ProgressEventRow[];
  clubReads: { id: string; status: string; club: { id: string; name: string } }[];
  /** The next club meeting about this book, if any of the reader's clubs has one. */
  nextMeeting: { id: string; title: string; starts_at: string; club_id: string } | null;
  /** Friends' and clubmates' ratings and reviews (RLS decides who), newest first. */
  reviews: BookReview[];
  /** Series info (from a Hardcover import), with other books of the series already in the catalog. */
  series: BookSeries | null;
  /** For a comic: its kind and issue number, and the Metron series it came from. */
  comic: BookComic | null;
  /** For a trade (from comic search or the Books tab): the issues it reprints and how many the viewer read singly. */
  collects: CollectsProgress | null;
  /** The entry this one was joined into (it was the same book twice): that page is the one to show. */
  mergedInto: string | null;
}

export interface BookComic {
  kind: ComicKind;
  issue_number: string | null;
  metron_series_id: string | null;
  /** Whoever added the book (only they can change its kind once set). */
  added_by_me: boolean;
}

export interface BookSeries {
  series_name: string;
  series_slug: string | null;
  series_position: number | null;
  series_count: number | null;
  siblings: { id: string; title: string; cover_url: string | null; series_position: number | null }[];
}

export interface BookReview {
  user_id: string;
  status: ShelfStatus;
  rating: number | null;
  review: string | null;
  review_has_spoilers: boolean;
  moods: string[];
  pace: "slow" | "medium" | "fast" | null;
  reviewed_at: string | null;
  profile: Pick<Profile, "username" | "display_name" | "avatar_url"> | null;
}

/** books columns the book page needs beyond BOOK_COLUMNS (series link, comic kind). */
const BOOK_PAGE_EXTRA_COLUMNS = "series_slug, comic_kind, issue_number, metron_series_id";

export async function getBookPage(bookId: string): Promise<BookPage | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();

  // Everything that only needs the book's id goes in one round trip. Only the series
  // neighbours (which need the book's series id) wait for a second one.
  const ownCopy = (columns: string) =>
    supabase.from("user_books").select(columns).eq("user_id", viewer.id).eq("book_id", bookId).maybeSingle();
  const [bookRow, shelf, clubReads, meeting, reviewRows, eventRows, addedByMe, collectsRow] = await Promise.all([
    supabase.from("books").select(`${BOOK_COLUMNS}, ${BOOK_PAGE_EXTRA_COLUMNS}`).eq("id", bookId).maybeSingle(),
    (async (): Promise<{ data: (ShelfEntry & ShelfOwnColumns) | null }> => {
      const columns = `${SHELF_COLUMNS}, own_genre, own_series_name, own_series_position`;
      let found = await ownCopy(columns);
      // Before the genre migration is deployed: the copy without its genre.
      if (found.error?.code === NO_SUCH_COLUMN) found = await ownCopy(withoutOwnGenre(columns));
      return { data: found.data as unknown as (ShelfEntry & ShelfOwnColumns) | null };
    })(),
    // RLS limits club_books to clubs the viewer belongs to.
    supabase.from("club_books").select("id, status, club:clubs!inner(id, name)").eq("book_id", bookId),
    // The next meeting about this book in any of the viewer's clubs (RLS limits meetings too).
    supabase
      .from("meetings")
      .select("id, title, starts_at, club_id, club_book:club_books!inner(book_id)")
      .eq("club_book.book_id", bookId)
      .gt("starts_at", new Date().toISOString())
      .order("starts_at")
      .limit(1)
      .maybeSingle(),
    supabase
      .from("user_books")
      .select("user_id, status, rating, review, review_has_spoilers, moods, pace, reviewed_at, profile:profiles(username, display_name, avatar_url)")
      .eq("book_id", bookId)
      .neq("user_id", viewer.id)
      .not("reviewed_at", "is", null)
      .order("reviewed_at", { ascending: false })
      .limit(30),
    // The viewer's own log for this book (a shelf row is unique per reader and book). Every
    // column, so the time read shows once its column exists and nothing breaks before.
    supabase
      .from("progress_events")
      .select("*")
      .eq("user_id", viewer.id)
      .eq("book_id", bookId)
      .order("created_at", { ascending: false })
      .limit(50),
    // Who added a book isn't readable; only whether it was you.
    supabase.rpc("book_added_by_me", { p_book: bookId }),
    // A trade's single issues, and the entry this one was joined into, in a query of its own so
    // the page still loads before that migration is live.
    (async () => {
      const found = await supabase.from("books").select("collects_metron_ids, collects_label, gcd_id, merged_into").eq("id", bookId).maybeSingle();
      return found.error ? supabase.from("books").select("collects_metron_ids, collects_label, gcd_id").eq("id", bookId).maybeSingle() : found;
    })(),
  ]);
  if (!bookRow.data) return null;
  type BookExtras = {
    series_slug: string | null;
    comic_kind: ComicKind | null;
    issue_number: string | null;
    metron_series_id: string | null;
  };
  const { series_slug, comic_kind, issue_number, metron_series_id, ...book } = bookRow.data as unknown as BookRow & BookExtras;

  const trade = collectsRow.error
    ? null
    : (collectsRow.data as {
        collects_metron_ids: string[] | null;
        collects_label: string | null;
        gcd_id: string | null;
        merged_into?: string | null;
      } | null);
  // The label alone when Metron didn't know the issues (nothing to count as read then).
  const collects: CollectsProgress | null = trade?.collects_label
    ? {
        ...(trade.collects_metron_ids?.length
          ? await collectsProgress(supabase, viewer.id, trade.collects_metron_ids, trade.collects_label)
          : { label: trade.collects_label, total: 0, read: 0 }),
        gcdId: trade.gcd_id ?? null,
      }
    : null;
  const comic: BookComic | null = comic_kind
    ? { kind: comic_kind, issue_number, metron_series_id, added_by_me: addedByMe.data === true }
    : null;

  let series: BookSeries | null = null;
  if (book.series_name) {
    const position = book.series_position == null ? null : Number(book.series_position);
    const { data: siblings } = book.hardcover_series_id
      ? await supabase
          .from("books")
          .select("id, title, cover_url, series_position")
          .eq("hardcover_series_id", book.hardcover_series_id)
          .neq("id", bookId)
          .order("series_position", { ascending: true, nullsFirst: false })
          .limit(12)
      : comic?.metron_series_id
        ? // Issues of the same run already in the catalog, from a few before this one.
          await supabase
            .from("books")
            .select("id, title, cover_url, series_position")
            .eq("metron_series_id", comic.metron_series_id)
            .neq("id", bookId)
            .gte("series_position", Math.max(0, (position ?? 0) - 5))
            .order("series_position", { ascending: true, nullsFirst: false })
            .limit(12)
        : { data: [] };
    series = {
      series_name: book.series_name,
      series_slug,
      series_position: position,
      series_count: book.series_count ?? null,
      siblings: ((siblings ?? []) as BookSeries["siblings"]).map((b) => ({
        ...b,
        series_position: b.series_position == null ? null : Number(b.series_position),
      })),
    };
  }

  const nextMeeting = meeting.data
    ? {
        id: meeting.data.id as string,
        title: meeting.data.title as string,
        starts_at: meeting.data.starts_at as string,
        club_id: meeting.data.club_id as string,
      }
    : null;
  const events = shelf.data
    ? ((eventRows.data ?? []).map((e) => ({ ...e, percent: Number(e.percent) })) as ProgressEventRow[])
    : [];

  const myCover = (shelf.data as { cover_url?: string | null } | null)?.cover_url;
  return {
    // Your own cover art for your copy, when you've chosen some.
    book: (myCover ? { ...book, cover_url: myCover } : book) as BookRow,
    shelf: shelf.data
      ? (withOwnPlacement({ ...shelf.data, progress_percent: Number(shelf.data.progress_percent) }) as ShelfEntry)
      : null,
    events,
    clubReads: (clubReads.data ?? []) as unknown as BookPage["clubReads"],
    nextMeeting,
    reviews: (reviewRows.data ?? []) as unknown as BookReview[],
    comic,
    collects,
    series,
    mergedInto: trade?.merged_into ?? null,
  };
}

export interface BookChapterData {
  lists: ChapterLists;
  chapters: Chapter[];
  audibleAsin: string | null;
  textSource: "epub" | "manual" | null;
  audioSource: "audnexus" | "manual" | null;
}

/** A book's text and audio chapter lists, merged into the list readers pick from. */
export const getBookChapters = cache(async (bookId: string): Promise<BookChapterData> => {
  const supabase = await createClient();
  const [{ data: rows }, { data: book }] = await Promise.all([
    supabase.from("book_chapters").select("kind, idx, title, start_percent, start_seconds").eq("book_id", bookId).order("idx"),
    supabase.from("books").select("audible_asin, audio_seconds, text_chapters_source, audio_chapters_source").eq("id", bookId).maybeSingle(),
  ]);
  const all = (rows ?? []) as { kind: string; title: string; start_percent: number | string | null; start_seconds: number | null }[];
  const lists: ChapterLists = {
    text: all.filter((r) => r.kind === "text").map((r) => ({ title: r.title, startPercent: Number(r.start_percent) })),
    audio: all.filter((r) => r.kind === "audio").map((r) => ({ title: r.title, startSeconds: r.start_seconds ?? 0 })),
    audioSeconds: book?.audio_seconds ?? null,
  };
  return {
    lists,
    chapters: mergeChapters(lists),
    audibleAsin: book?.audible_asin ?? null,
    textSource: book?.text_chapters_source ?? null,
    audioSource: book?.audio_chapters_source ?? null,
  };
});

export interface MemberProgress {
  user_id: string;
  progress_percent: number;
  status: ShelfStatus;
  format: ReadingFormat | null;
  total_pages: number | null;
  total_seconds: number | null;
  spoiler_shield: boolean;
}

/** Club members' positions in a book (RLS shows clubmates' shelves, never across a block). */
export async function getMembersProgress(bookId: string, userIds: string[]): Promise<MemberProgress[]> {
  if (userIds.length === 0) return [];
  const supabase = await createClient();
  const { data } = await supabase
    .from("user_books")
    .select("user_id, progress_percent, status, format, total_pages, total_seconds, spoiler_shield")
    .eq("book_id", bookId)
    .in("user_id", userIds);
  return (data ?? []).map((r) => ({ ...r, progress_percent: Number(r.progress_percent) })) as MemberProgress[];
}

/** Everyone's place in a club read, with where they were a week ago (RLS leaves out private readers). */
export async function getClubRace(clubBookId: string): Promise<RaceRow[]> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("club_race", { p_club_book: clubBookId });
  type Row = { user_id: string; progress_percent: number | string; status: ShelfStatus; week_ago_percent: number | string };
  return ((data ?? []) as Row[]).map((r) => ({
    user_id: r.user_id,
    percent: Number(r.progress_percent),
    week_ago_percent: Number(r.week_ago_percent),
    finished: r.status === "finished",
  }));
}

/** Days read this week, books this year and streak for each clubmate whose reading you can see. */
export async function getClubLeaderboard(clubId: string, timeZone: string): Promise<BoardRow[]> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("club_leaderboard", { p_club: clubId, p_tz: timeZone });
  return rankBoard((data ?? []) as BoardRow[]);
}

// ---------------------------------------------------------------------------
// Meetings
// ---------------------------------------------------------------------------

export type RsvpResponse = "going" | "maybe" | "not_going";

export interface MeetingRow {
  id: string;
  club_id: string;
  club_book_id: string | null;
  title: string;
  starts_at: string;
  ends_at: string | null;
  timezone: string;
  location: string | null;
  video_url: string | null;
  notes: string | null;
  updated_at: string;
  rsvps: { user_id: string; response: RsvpResponse; profile: Pick<Profile, "username" | "display_name" | "avatar_url"> | null }[];
  club_book: { book: { id: string; title: string } } | null;
}

const MEETING_COLUMNS =
  "id, club_id, club_book_id, title, starts_at, ends_at, timezone, location, video_url, notes, updated_at, rsvps:meeting_rsvps(user_id, response, profile:profiles(username, display_name, avatar_url)), club_book:club_books(book:books(id, title))";

/** Upcoming (including ones that started in the last 6 hours) and recent past meetings. */
export async function getClubMeetings(clubId: string): Promise<{ upcoming: MeetingRow[]; past: MeetingRow[] }> {
  const supabase = await createClient();
  const cutoff = new Date(Date.now() - 6 * 3600_000).toISOString();
  const [upcoming, past] = await Promise.all([
    supabase.from("meetings").select(MEETING_COLUMNS).eq("club_id", clubId).gte("starts_at", cutoff).order("starts_at"),
    supabase
      .from("meetings")
      .select(MEETING_COLUMNS)
      .eq("club_id", clubId)
      .lt("starts_at", cutoff)
      .order("starts_at", { ascending: false })
      .limit(20),
  ]);
  if (upcoming.error) throw upcoming.error;
  return {
    upcoming: (upcoming.data ?? []) as unknown as MeetingRow[],
    past: (past.data ?? []) as unknown as MeetingRow[],
  };
}

export async function getMeeting(meetingId: string): Promise<MeetingRow | null> {
  const supabase = await createClient();
  const { data } = await supabase.from("meetings").select(MEETING_COLUMNS).eq("id", meetingId).maybeSingle();
  return (data as unknown as MeetingRow | null) ?? null;
}

// ---------------------------------------------------------------------------
// Discussion
// ---------------------------------------------------------------------------

export interface CommentRow {
  id: string;
  parent_id: string | null;
  author_id: string | null;
  body: string;
  anchor_percent: number;
  anchor_label: string | null;
  created_at: string;
  edited_at: string | null;
  deleted_at: string | null;
  hidden_at: string | null;
  author: Pick<Profile, "display_name" | "username" | "avatar_url"> | null;
  /** Reactions the viewer can see (the database hides them across a block). */
  reactions: { kind: string; user_id: string }[];
}

export interface DiscussionSummary {
  visible_count: number;
  locked_count: number;
  viewer_percent: number;
  next_locked_percent: number | null;
}

export interface Discussion {
  clubBook: { id: string; club_id: string; status: string; book: BookRow };
  comments: CommentRow[];
  summary: DiscussionSummary;
  myShelf: ShelfEntry | null;
}

/** Comments the viewer may see (the spoiler gate is RLS) plus a count of what's still locked. */
export async function getDiscussion(clubBookId: string): Promise<Discussion | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data: clubBook } = await supabase
    .from("club_books")
    .select(`id, club_id, status, cover_url, book:books!inner(${BOOK_COLUMNS})`)
    .eq("id", clubBookId)
    .maybeSingle();
  if (!clubBook) return null;
  // The club's cover art (owner's pick by default, or one an admin chose).
  const book = { ...(clubBook.book as unknown as BookRow), ...(clubBook.cover_url ? { cover_url: clubBook.cover_url as string } : {}) };

  const [comments, summary, shelf] = await Promise.all([
    supabase
      .from("comments")
      .select(
        "id, parent_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url), reactions:comment_reactions(kind, user_id)",
      )
      .eq("club_book_id", clubBookId)
      .order("anchor_percent")
      .order("created_at")
      .limit(500),
    supabase.rpc("discussion_summary", { p_club_book: clubBookId }),
    supabase.from("user_books").select(SHELF_COLUMNS).eq("user_id", viewer.id).eq("book_id", book.id).maybeSingle(),
  ]);
  if (comments.error) throw comments.error;
  const s = (summary.data as DiscussionSummary[] | null)?.[0];

  return {
    clubBook: { id: clubBook.id, club_id: clubBook.club_id, status: clubBook.status, book },
    comments: (comments.data ?? []).map((c) => ({ ...c, anchor_percent: Number(c.anchor_percent), reactions: c.reactions ?? [] })) as unknown as CommentRow[],
    summary: {
      visible_count: Number(s?.visible_count ?? 0),
      locked_count: Number(s?.locked_count ?? 0),
      viewer_percent: Number(s?.viewer_percent ?? 0),
      next_locked_percent: s?.next_locked_percent == null ? null : Number(s.next_locked_percent),
    },
    myShelf: shelf.data ? ({ ...shelf.data, progress_percent: Number(shelf.data.progress_percent) } as ShelfEntry) : null,
  };
}

/**
 * Record that the viewer opened a discussion, and get back what counts as new for this sitting
 * (see visit_discussion in the database). Best effort: a failure just means no "New" markers.
 */
export async function visitDiscussion(clubBookId: string): Promise<DiscussionNews> {
  const none: DiscussionNews = { newSince: null, unlockedFrom: null };
  const viewer = await getViewer();
  if (!viewer) return none;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("visit_discussion", { p_club_book: clubBookId });
  const row = (data as { new_since: string | null; unlocked_from: number | string | null }[] | null)?.[0];
  if (error || !row) return none;
  return { newSince: row.new_since, unlockedFrom: row.unlocked_from == null ? null : Number(row.unlocked_from) };
}

// ---------------------------------------------------------------------------
// Book rounds (ranked voting) and polls
// ---------------------------------------------------------------------------

export type RoundStatus = "nominating" | "voting" | "closed";

export interface RoundRow {
  id: string;
  club_id: string;
  title: string;
  status: RoundStatus;
  nominations_per_member: number;
  winner_book_id: string | null;
  created_at: string;
  closed_at: string | null;
}

export interface NominationRow {
  id: string;
  book_id: string;
  nominated_by: string | null;
  pitch: string | null;
  book: BookRow;
  nominator: Pick<Profile, "username" | "display_name"> | null;
}

export interface RoundResult {
  nomination_id: string;
  book_id: string;
  points: number;
  first_place: number;
  ballots: number;
}

export interface RoundDetail {
  round: RoundRow;
  nominations: NominationRow[];
  myBallot: string[] | null;
  results: RoundResult[];
}

const ROUND_COLUMNS = "id, club_id, title, status, nominations_per_member, winner_book_id, created_at, closed_at";

export async function getRounds(clubId: string): Promise<RoundRow[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("book_rounds")
    .select(ROUND_COLUMNS)
    .eq("club_id", clubId)
    .order("created_at", { ascending: false })
    .limit(20);
  if (error) throw error;
  return (data ?? []) as RoundRow[];
}

export async function getRound(roundId: string): Promise<RoundDetail | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data: round } = await supabase.from("book_rounds").select(ROUND_COLUMNS).eq("id", roundId).maybeSingle();
  if (!round) return null;
  const [noms, ballot, results] = await Promise.all([
    supabase
      .from("round_nominations")
      .select(`id, book_id, nominated_by, pitch, book:books!inner(${BOOK_COLUMNS}), nominator:profiles!round_nominations_nominated_by_fkey(username, display_name)`)
      .eq("round_id", roundId)
      .order("created_at"),
    supabase.from("round_ballots").select("ranking").eq("round_id", roundId).eq("user_id", viewer.id).maybeSingle(),
    round.status === "closed" ? supabase.rpc("round_results", { p_round: roundId }) : Promise.resolve({ data: [] }),
  ]);
  return {
    round: round as RoundRow,
    nominations: (noms.data ?? []) as unknown as NominationRow[],
    myBallot: (ballot.data?.ranking as string[] | undefined) ?? null,
    results: ((results.data ?? []) as RoundResult[]).map((r) => ({
      ...r,
      points: Number(r.points),
      first_place: Number(r.first_place),
      ballots: Number(r.ballots),
    })),
  };
}

export interface PollRow {
  id: string;
  question: string;
  allow_multiple: boolean;
  closes_at: string | null;
  closed_at: string | null;
  created_by: string | null;
  created_at: string;
  creator: Pick<Profile, "username" | "display_name"> | null;
  options: { id: string; label: string; position: number }[];
  votes: { option_id: string; user_id: string }[];
}

export async function getPolls(clubId: string, limit = 10): Promise<PollRow[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("polls")
    .select(
      "id, question, allow_multiple, closes_at, closed_at, created_by, created_at, creator:profiles!polls_created_by_fkey(username, display_name), options:poll_options(id, label, position), votes:poll_votes(option_id, user_id)",
    )
    .eq("club_id", clubId)
    .order("created_at", { ascending: false })
    .limit(limit);
  if (error) throw error;
  return ((data ?? []) as unknown as PollRow[]).map((p) => ({ ...p, options: [...p.options].sort((a, b) => a.position - b.position) }));
}

// ---------------------------------------------------------------------------
// People: friends, blocks, profiles
// ---------------------------------------------------------------------------

export type PersonSummary = Pick<Profile, "id" | "username" | "display_name" | "avatar_url">;

export interface FriendshipRow {
  id: string;
  requester_id: string;
  addressee_id: string;
  status: "pending" | "accepted";
  created_at: string;
  requester: PersonSummary | null;
  addressee: PersonSummary | null;
}

export interface FriendsOverview {
  friends: (PersonSummary & { friendshipId: string })[];
  incoming: (PersonSummary & { friendshipId: string })[];
  outgoing: (PersonSummary & { friendshipId: string })[];
  blocked: PersonSummary[];
}

const PERSON = "id, username, display_name, avatar_url";

export async function getFriendsOverview(): Promise<FriendsOverview> {
  const viewer = await getViewer();
  const empty = { friends: [], incoming: [], outgoing: [], blocked: [] };
  if (!viewer) return empty;
  const supabase = await createClient();
  const [rows, blocks] = await Promise.all([
    supabase
      .from("friendships")
      .select(
        `id, requester_id, addressee_id, status, created_at, requester:profiles!friendships_requester_id_fkey(${PERSON}), addressee:profiles!friendships_addressee_id_fkey(${PERSON})`,
      )
      .order("created_at", { ascending: false }),
    // Profiles RLS hides blocked people even from the blocker, so this goes through an RPC.
    supabase.rpc("my_blocks"),
  ]);
  if (rows.error) throw rows.error;
  const overview: FriendsOverview = { ...empty, blocked: [] };
  for (const f of (rows.data ?? []) as unknown as FriendshipRow[]) {
    const other = f.requester_id === viewer.id ? f.addressee : f.requester;
    if (!other) continue; // hidden by a block
    const entry = { ...other, friendshipId: f.id };
    if (f.status === "accepted") overview.friends.push(entry);
    else if (f.addressee_id === viewer.id) overview.incoming.push(entry);
    else overview.outgoing.push(entry);
  }
  overview.blocked = (blocks.data ?? []) as PersonSummary[];
  overview.friends.sort((a, b) => a.display_name.localeCompare(b.display_name));
  return overview;
}

/** Find people by username or name. Blocked people never appear (profiles RLS). */
export async function searchPeople(query: string): Promise<PersonSummary[]> {
  const viewer = await getViewer();
  const q = query.toLowerCase().replace(/[^a-z0-9_ ]/g, "").trim().slice(0, 40);
  if (!viewer || q.length < 2) return [];
  const supabase = await createClient();
  const { data } = await supabase
    .from("profiles")
    .select(PERSON)
    // Values are quoted for PostgREST; q is already reduced to letters, digits, _ and spaces.
    .or(`username.ilike."${q.replace(/ /g, "_")}%",display_name.ilike."%${q}%"`)
    .neq("id", viewer.id)
    .not("onboarded_at", "is", null)
    .limit(10);
  return (data ?? []) as PersonSummary[];
}

export interface FriendSuggestion extends PersonSummary, SuggestionWhy {}

/**
 * People you likely already know and aren't friends with yet: invite ties, clubmates, friends
 * of friends. The database applies blocks, the "who can send me requests" setting and the
 * finished-sign-up rule (friend_suggestions()). Empty for most people; show nothing then.
 */
export async function getFriendSuggestions(limit = 8): Promise<FriendSuggestion[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("friend_suggestions", { p_limit: limit });
  if (error) return [];
  return ((data ?? []) as FriendSuggestion[]).filter((s) => isSuggestionReason(s.reason));
}

export interface FriendActivity {
  id: number;
  percent: number;
  format: ReadingFormat;
  created_at: string;
  user: PersonSummary | null;
  book: Pick<BookRow, "id" | "title" | "authors" | "cover_url"> | null;
  /** Cheers on this entry (RLS hides any from people across a block). */
  cheers: CheerRow[];
}

/**
 * Recent progress from friends (RLS: shelves are visible to friends and clubmates), one entry per
 * friend, book and day (see domain/friend-feed). `gain` is the points read that day, when known.
 */
export async function getFriendActivity(friendIds: string[], limit = 20): Promise<(FriendActivity & { gain: number | null })[]> {
  if (friendIds.length === 0) return [];
  const supabase = await createClient();
  const { data } = await supabase
    .from("progress_events")
    .select(
      `id, percent, format, created_at, user:profiles!progress_events_user_id_fkey(${PERSON}), book:books(id, title, authors, cover_url), ${OWN_COPY_COVER}, cheers(emoji, from_user)`,
    )
    .in("user_id", friendIds)
    .order("created_at", { ascending: false })
    // The reader logs often; read enough raw logs to fill `limit` rows after collapsing.
    .limit(limit * 15);
  const raw = ((data ?? []) as unknown as (FriendActivity & OwnCopyCover)[]).map((a) => ({ ...withCopyCover(a), percent: Number(a.percent), cheers: a.cheers ?? [] }));
  return collapseFriendActivity(raw, limit).map(({ latest, gain }) => ({ ...latest, gain }));
}

export interface AchievementFeedItem {
  id: number;
  user: PersonSummary;
  key: string;
  level: number;
  level_count: number;
  yearly: boolean;
  earned_at: string;
  cheers: CheerRow[];
}

/** Achievements friends earned lately (never the first-day backfill), with their cheers. */
export async function getAchievementFeed(people: PersonSummary[], limit = 20): Promise<AchievementFeedItem[]> {
  if (people.length === 0) return [];
  const supabase = await createClient();
  const { data } = await supabase.rpc("achievement_feed", { p_users: people.map((p) => p.id), p_days: 14, p_limit: limit });
  type Row = Omit<AchievementFeedItem, "user"> & { user_id: string };
  const rows = (data ?? []) as Row[];
  // The feed only names the people it was asked about, so their names and photos are already here.
  const byId = new Map(people.map(({ id, username, display_name, avatar_url }): [string, PersonSummary] => [id, { id, username, display_name, avatar_url }]));
  return rows.flatMap(({ user_id, ...r }) => {
    const user = byId.get(user_id);
    return user ? [{ ...r, id: Number(r.id), user, cheers: r.cheers ?? [] }] : [];
  });
}

/** Your own trophy case, for Home's "almost there" nudge. */
export async function getMyAchievements(): Promise<BoardEntry[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data } = await supabase.rpc("achievement_board", { p_user: viewer.id, p_tz: await getViewerTimeZone() });
  return ((data ?? []) as BoardEntry[]).map((a) => ({ ...a, value: Number(a.value) }));
}

export interface ReadingNowRow {
  user: PersonSummary;
  book: Pick<BookRow, "id" | "title" | "authors" | "cover_url">;
  started_at: string;
  updated_at: string;
  /** "log" when it came from a progress log (widget, Audible share, log sheet), not the reader. */
  via: PresenceVia;
}

/**
 * Who is reading right now: a book open in the app, or a progress log in the last few minutes.
 * RLS shows only people whose shelf you can see and who left "Show when I'm reading" on;
 * stale ones are dropped here.
 */
export async function getReadingNow(userIds?: string[]): Promise<ReadingNowRow[]> {
  const viewer = await getViewer();
  if (!viewer || userIds?.length === 0) return [];
  const supabase = await createClient();
  const since = new Date(Date.now() - PRESENCE_LOG_FRESH_SECONDS * 1000).toISOString();
  // Presence has no shelf row of its own to follow, so each reader's chosen covers come along
  // through their profile (RLS only returns shelves the viewer may see).
  let query = supabase
    .from("reading_presence")
    .select(`started_at, updated_at, via, user:profiles(${PERSON}, covers:user_books(book_id, cover_url)), book:books(id, title, authors, cover_url)`)
    .not("user.covers.cover_url", "is", null)
    .neq("user_id", viewer.id)
    .gte("updated_at", since)
    .order("started_at", { ascending: false })
    .limit(30);
  if (userIds) query = query.in("user_id", userIds);
  const { data } = await query;
  type Row = Omit<ReadingNowRow, "user"> & { user: (PersonSummary & { covers?: { book_id: string; cover_url: string }[] }) | null };
  return ((data ?? []) as unknown as Row[])
    .filter((r) => r.user && r.book && isReadingNow(r.updated_at, new Date(), r.via))
    .map(({ user, book, ...r }) => {
      const { covers, ...person } = user!;
      const own = covers?.find((c) => c.book_id === book.id)?.cover_url;
      return { ...r, user: person, book: own ? { ...book, cover_url: own } : book };
    });
}

/**
 * When each of these people was last active (app or website open, a cheer, a comment...), by
 * id. RLS leaves out anyone whose shelf you can't see or who turned "Show when I'm reading" off.
 */
export async function getLastActive(userIds: string[]): Promise<{ userId: string; at: string }[]> {
  if (userIds.length === 0) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("user_last_active").select("user_id, active_at").in("user_id", userIds);
  return (data ?? []).map((r) => ({ userId: r.user_id as string, at: r.active_at as string }));
}

/** What each friend is up to (reading now, their newest progress, when they were last around), for the Friends bar and list. */
export function buildFriendStatuses(readingNow: ReadingNowRow[], activity: FriendActivity[], lastActive: { userId: string; at: string }[] = []) {
  return friendStatuses(
    readingNow.map((r) => ({ userId: r.user.id, book: r.book, startedAt: r.started_at, loggedAt: r.via === "log" ? r.updated_at : null })),
    activity.flatMap((a) => (a.user && a.book ? [{ userId: a.user.id, book: a.book, percent: a.percent, at: a.created_at }] : [])),
    lastActive,
  );
}

export interface CheerReceived {
  id: string;
  emoji: Cheer;
  created_at: string;
  from: PersonSummary | null;
  event: { id: number; percent: number; book: Pick<BookRow, "id" | "title" | "authors" | "cover_url"> | null } | null;
  /** Set instead of event when the cheer is on one of your achievements. */
  achievement: { id: number; key: string; level: number } | null;
}

const CHEER_RECEIVED = `id, emoji, created_at, from:profiles!cheers_from_user_fkey(${PERSON}), event:progress_events(id, percent, book:books(id, title, authors, cover_url), ${OWN_COPY_COVER}), achievement:user_achievements(id, key, level)`;

/** Cheers other people gave your progress lately, newest first: Home's line, until you clear it. */
export async function getCheersForMe(days = 14, limit = 12): Promise<CheerReceived[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const [rows, { data: settings }] = await Promise.all([
    cheersReceived(viewer.id, days, limit),
    // Cheers you cleared (the ✕ on Home, or reading the cheer notification) stay off Home.
    supabase.from("user_settings").select("cheers_cleared_at").eq("user_id", viewer.id).maybeSingle(),
  ]);
  const cleared = settings?.cheers_cleared_at ? Date.parse(settings.cheers_cleared_at) : 0;
  return rows.filter((c) => Date.parse(c.created_at) > cleared);
}

/**
 * Every cheer you received lately, cleared or not: rows in Social's Friend activity, where the
 * cheers line on Home and the cheer notifications lead.
 */
export async function getCheerHistory(days = 30, limit = 60): Promise<CheerReceived[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  return cheersReceived(viewer.id, days, limit);
}

async function cheersReceived(userId: string, days: number, limit: number): Promise<CheerReceived[]> {
  const supabase = await createClient();
  const since = new Date(Date.now() - days * 86_400_000).toISOString();
  const { data } = await supabase
    .from("cheers")
    .select(CHEER_RECEIVED)
    .eq("to_user", userId)
    .gte("created_at", since)
    .order("created_at", { ascending: false })
    .limit(limit);
  type Row = Omit<CheerReceived, "event"> & { event: (NonNullable<CheerReceived["event"]> & OwnCopyCover) | null };
  // They cheered your reading, so the book shows your own cover art, like the rest of the page.
  return ((data ?? []) as unknown as Row[])
    .filter((c) => c.from && isCheer(c.emoji))
    .map((c) => ({ ...c, event: c.event && withCopyCover(c.event) }));
}

/** Takes the cheers line off Home (on every device) and marks your cheer notifications read. */
export async function clearMyCheers(): Promise<boolean> {
  const supabase = await createClient();
  const { error } = await supabase.rpc("clear_my_cheers");
  return !error;
}

export interface PersonPage {
  person: PersonSummary & { bio: string | null; favorite_genres: string[] };
  /** Their bookplate, when they made one. */
  bookplate: Bookplate | null;
  isMe: boolean;
  /** From profile_access(): whether their privacy settings let the viewer see the shelf or send a request. */
  canSeeShelf: boolean;
  acceptsFriendRequests: boolean;
  friendship: { id: string; status: "pending" | "accepted"; incoming: boolean } | null;
  blockedByMe: boolean;
  sharedClubs: { id: string; name: string }[];
  /** Their whole shelf, newest activity first (empty when it isn't shared with the viewer). */
  shelf: (ShelfEntry & { book: BookRow })[];
  collections: ShelfCollection[];
  /** This calendar year's goal (in books, pages or hours) and how far along it is, when the viewer can see their shelf and they set one. */
  goal: { year: number; unit: GoalUnit; target: number; finished: number } | null;
  /** Books this year and all time, current streak, days read this week (null when hidden from the viewer). */
  summary: ReaderSummary | null;
  /** The reader portrait's numbers from reader_portrait() (null when hidden from the viewer, or not deployed yet). */
  portrait: ReaderPortrait | null;
  /** Trophy case from achievement_board(): empty when their reading is hidden from the viewer. */
  achievements: BoardEntry[];
  /** How the owner arranged the bookcase on their profile (defaults until they choose). */
  bookcase: ProfileBookcase;
  /** The shelf style their bookcase stands on and the keepsakes set out (only ones they've earned). */
  shelfLook: ShelfLook;
  /** Their stacks' names by id (empty when their shelf isn't shared with the viewer). */
  stacks: Record<string, string>;
}

export interface ReaderSummary {
  books_this_year: number;
  books_all_time: number;
  streak: number;
  days_this_week: number;
}

type PersonRow = PersonSummary & { bio: string | null; favorite_genres: string[]; bookplate?: unknown };

/**
 * Who a username belongs to, read once per request. Their page asks this first, so that
 * everything keyed by their id (getPerson's own reads, their theme, guestbook and quotes)
 * can go to the database side by side in one more round.
 */
export const findPerson = cache(async (username: string): Promise<PersonRow | null> => {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const find = (columns: string) => supabase.from("profiles").select(columns).eq("username", username.toLowerCase()).maybeSingle();
  let found = await find(`${PERSON}, bio, favorite_genres, bookplate`);
  // Before the bookplate migration is live: the profile as it was.
  if (found.error?.code === NO_SUCH_COLUMN) found = await find(`${PERSON}, bio, favorite_genres`);
  return found.data as unknown as PersonRow | null;
});

export async function getPerson(username: string): Promise<PersonPage | null> {
  const [viewer, person] = await Promise.all([getViewer(), findPerson(username)]);
  if (!viewer || !person) return null;
  const supabase = await createClient();

  const year = new Date().getUTCFullYear();
  const timeZone = await getViewerTimeZone();
  const shelfColumns = `${SHELF_COLUMNS}, stack_id, stack_position, own_series_name, own_series_position, own_genre, book:books!inner(${SHELF_BOOK_COLUMNS})`;
  const [friendship, block, theirClubs, myClubs, shelf, goal, access, collections, summary, achievements, bookcase, stacks, portrait] = await Promise.all([
    supabase
      .from("friendships")
      .select("id, status, requester_id")
      .or(`and(requester_id.eq.${viewer.id},addressee_id.eq.${person.id}),and(requester_id.eq.${person.id},addressee_id.eq.${viewer.id})`)
      .maybeSingle(),
    supabase.from("blocks").select("blocked_id").eq("blocker_id", viewer.id).eq("blocked_id", person.id).maybeSingle(),
    supabase.from("club_memberships").select("club:clubs(id, name)").eq("user_id", person.id),
    supabase.from("club_memberships").select("club_id").eq("user_id", viewer.id),
    // profile_shelf() blanks the dates when the owner hides them from others.
    (async (): Promise<{ data: unknown[] | null }> => {
      const serve = (columns: string) =>
        supabase.rpc("profile_shelf", { p_user: person.id }).select(columns).order("updated_at", { ascending: false }).limit(2000);
      let served = await serve(shelfColumns);
      // Before the genre migration is deployed: the shelf without each copy's genre.
      if (served.error?.code === NO_SUCH_COLUMN) served = await serve(withoutOwnGenre(shelfColumns));
      if (!served.error) return { data: served.data as unknown[] };
      // Any other failure shows no books rather than books with dates their owner may hide.
      if (served.error.code !== "PGRST202") {
        console.warn("profile_shelf failed", served.error.message);
        return { data: [] };
      }
      // Before the migration is deployed the function doesn't exist: read the table as before.
      const direct = await supabase
        .from("user_books")
        .select(`${SHELF_COLUMNS}, own_series_name, own_series_position, book:books!inner(${SHELF_BOOK_COLUMNS})`)
        .eq("user_id", person.id)
        .order("updated_at", { ascending: false })
        .limit(2000);
      return { data: direct.data as unknown[] | null };
    })(),
    // Nothing for someone whose reading the viewer can't see. Before the own-goals migration
    // is live it reads the books goal and counts the year's finishes, as it used to.
    loadYearGoal(supabase, person.id, year, timeZone, async () => {
      const finished = await supabase
        .from("user_books")
        .select("id", { count: "exact", head: true })
        .eq("user_id", person.id)
        .eq("status", "finished")
        .gte("finished_on", `${year}-01-01`)
        .lte("finished_on", `${year}-12-31`);
      return finished.count ?? 0;
    }),
    supabase.rpc("profile_access", { p_user: person.id }).maybeSingle<{ can_see_shelf: boolean; accepts_friend_requests: boolean }>(),
    loadCollections(supabase, person.id),
    // Returns no row when their privacy settings hide their reading from the viewer.
    supabase.rpc("reader_summary", { p_user: person.id, p_tz: timeZone }).maybeSingle<ReaderSummary>(),
    // Same rule: nothing for someone whose reading the viewer can't see.
    supabase.rpc("achievement_board", { p_user: person.id, p_tz: timeZone }),
    // How the owner arranged their profile's bookcase; no row when the viewer can't see it.
    supabase.rpc("profile_bookcase", { p_user: person.id }).maybeSingle(),
    // Their stacks (RLS: people who can see their reading).
    supabase.from("book_stacks").select("id, name").eq("user_id", person.id),
    // Null when their reading is hidden from the viewer.
    supabase.rpc("reader_portrait", { p_user: person.id, p_tz: timeZone }),
  ]);
  const mine = new Set((myClubs.data ?? []).map((m) => m.club_id));
  return {
    person: { id: person.id, username: person.username, display_name: person.display_name, avatar_url: person.avatar_url, bio: person.bio, favorite_genres: person.favorite_genres },
    bookplate: parseBookplate(person.bookplate),
    isMe: person.id === viewer.id,
    // Falls back to the old rule (friends or clubmates) if the RPC isn't deployed yet.
    canSeeShelf:
      person.id === viewer.id ||
      (access.data ? access.data.can_see_shelf : friendship.data?.status === "accepted" ||
          ((theirClubs.data ?? []) as unknown as { club: { id: string } | null }[]).some((r) => !!r.club && mine.has(r.club.id))),
    acceptsFriendRequests: access.data?.accepts_friend_requests ?? true,
    friendship: friendship.data
      ? { id: friendship.data.id, status: friendship.data.status, incoming: friendship.data.requester_id === person.id }
      : null,
    blockedByMe: !!block.data,
    sharedClubs: ((theirClubs.data ?? []) as unknown as { club: { id: string; name: string } | null }[])
      .map((r) => r.club)
      .filter((c): c is { id: string; name: string } => !!c && mine.has(c.id)),
    collections,
    shelf: withTitleSeries(
      ((shelf.data ?? []) as unknown as (ShelfEntry & ShelfOwnColumns & { book: BookRow })[]).map((e) =>
        withOwnPlacement(withOwnCover({ ...e, progress_percent: Number(e.progress_percent) })),
      ),
    ),
    goal: goal ? { year, unit: goal.unit, target: goal.target, finished: goal.done } : null,
    summary: summary.data ?? null,
    portrait: parsePortrait(portrait.data),
    achievements: ((achievements.data ?? []) as BoardEntry[]).map((a) => ({ ...a, value: Number(a.value) })),
    bookcase: parseProfileBookcase(bookcase.data as Record<string, unknown> | null),
    shelfLook: parseShelfLook(bookcase.data as Record<string, unknown> | null),
    stacks: Object.fromEntries(((stacks.data ?? []) as { id: string; name: string }[]).map((r) => [r.id, r.name])),
  };
}

// ---------------------------------------------------------------------------
// Moderation
// ---------------------------------------------------------------------------

export interface ReportRow {
  id: string;
  subject_type: "user" | "comment" | "club" | "meeting" | "quote" | "guestbook" | "friend_note";
  subject_id: string;
  reason: string;
  details: string | null;
  status: "open" | "actioned" | "dismissed";
  created_at: string;
  reporter: Pick<Profile, "display_name"> | null;
}

/** Reports about a club's content, for its admins (RLS returns nothing to others). */
export async function getClubReports(clubId: string): Promise<{ reports: ReportRow[]; comments: Map<string, CommentRow & { club_book_id: string }> }> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("reports")
    .select("id, subject_type, subject_id, reason, details, status, created_at, reporter:profiles!reports_reporter_id_fkey(display_name)")
    .eq("club_id", clubId)
    .order("status")
    .order("created_at", { ascending: false })
    .limit(100);
  const reports = (data ?? []) as unknown as ReportRow[];
  const commentIds = reports.filter((r) => r.subject_type === "comment").map((r) => r.subject_id);
  const comments = new Map<string, CommentRow & { club_book_id: string }>();
  if (commentIds.length) {
    // Admins see hidden comments; spoiler gating still applies to what they've read.
    const { data: rows } = await supabase
      .from("comments")
      .select(
        "id, club_book_id, parent_id, author_id, body, anchor_percent, anchor_label, created_at, edited_at, deleted_at, hidden_at, author:profiles!comments_author_id_fkey(display_name, username, avatar_url)",
      )
      .in("id", commentIds);
    for (const c of (rows ?? []) as unknown as (CommentRow & { club_book_id: string })[]) comments.set(c.id, c);
  }
  return { reports, comments };
}

export interface OperatorReport {
  id: string;
  subject_type: "user" | "comment" | "club" | "meeting" | "quote" | "guestbook" | "friend_note";
  subject_id: string;
  reason: string;
  details: string | null;
  status: "open" | "actioned" | "dismissed";
  resolution_note: string | null;
  created_at: string;
  reporter_name: string | null;
  club_id: string | null;
  club_name: string | null;
  target_user_id: string | null;
  target_name: string | null;
  target_username: string | null;
  content: string | null;
  content_gone: boolean;
}

/** Whether the signed-in person runs Book Worms. */
export async function isOperator(): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("is_operator");
  return data === true;
}

/** Every report, open first, for the people who run Book Worms. Null for anyone else. */
export async function getOperatorReports(): Promise<OperatorReport[] | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("operator_reports", { p_limit: 200 });
  if (error) return null;
  return (data ?? []) as OperatorReport[];
}

export interface OperatorFeedback {
  id: string;
  body: string;
  platform: "web" | "ios";
  screen: string | null;
  app_version: string | null;
  device: string | null;
  source: "app" | "testflight";
  created_at: string;
  handled_at: string | null;
  sender_name: string | null;
  sender_username: string | null;
}

/** In-app feedback for the people who run Book Worms; null for everyone else. */
export async function getOperatorFeedback(): Promise<OperatorFeedback[] | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("operator_feedback", { p_limit: 200 });
  if (error) return null;
  return (data ?? []) as OperatorFeedback[];
}

export async function countOperatorOpenReports(): Promise<number> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("operator_open_report_count");
  return typeof data === "number" ? data : 0;
}

export async function countOpenReports(clubId: string): Promise<number> {
  const supabase = await createClient();
  const { count } = await supabase
    .from("reports")
    .select("id", { count: "exact", head: true })
    .eq("club_id", clubId)
    .eq("status", "open");
  return count ?? 0;
}

// ---------------------------------------------------------------------------
// Wishlist overlap
// ---------------------------------------------------------------------------

export interface ClubWishlistShare {
  user_id: string;
  /** null = their "Want to read" list; otherwise a custom shelf. */
  collection_id: string | null;
}

export interface WishlistOverlap {
  match_key: string;
  book_id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
  wanted_by: string[];
  wanted_count: number;
  in_club: boolean;
  nominated: boolean;
}

/** Who has brought a wishlist to the club (not what's on it). */
export async function getClubWishlists(clubId: string): Promise<ClubWishlistShare[]> {
  const supabase = await createClient();
  const { data, error } = await supabase.from("club_wishlists").select("user_id, collection_id").eq("club_id", clubId);
  // Before the migration is deployed the table doesn't exist.
  if (error) return [];
  return (data ?? []) as ClubWishlistShare[];
}

/** Books at least two members brought, most wanted first. Editions are matched in the database. */
export async function getWishlistOverlap(clubId: string, limit = 50): Promise<WishlistOverlap[]> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("club_wishlist_overlap", { p_club: clubId, p_limit: limit });
  if (error) return [];
  return ((data ?? []) as WishlistOverlap[]).map((r) => ({ ...r, wanted_count: Number(r.wanted_count) }));
}

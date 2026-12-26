import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import {
  freshWishes,
  listPrivacy,
  wishNote,
  wishRows,
  type ClubMember,
  type ClubWish,
  type ShelfBook,
} from "@/domain/club-wishlists";
import { DEFAULT_SETTINGS } from "@/domain/settings";
import { withinTaste, type SuggestionRow } from "@/domain/discovery";
import type { SubjectProfile } from "@/domain/similar";
import {
  addOutsideRatings,
  favouriteBooks,
  minLength,
  quietly,
  readerContext,
  subjectsByWork,
  type SeedBook,
} from "@/lib/discovery";
import { CLUB_MEMBER_COLUMNS } from "@/lib/reads";

/**
 * What a club's Wishlists page shows under the overlaps: what the others want to read, and which
 * of it suits the reader. The website's page and GET /api/v1/clubs/<id>/wishlists (the iPhone
 * app) both read it from here; the picking and the wording are in src/domain/club-wishlists.ts.
 */

/** Open Library only sharpens the reasons, so a slow day there mustn't hold the page up. */
const OUTSIDE_MS = 2500;
/** Works asked about in one search: the address would get too long past this. */
const LOOKUPS = 50;
const LOVED = 12;

function inTime<T>(work: Promise<T>, fallback: T): Promise<T> {
  let timer: NodeJS.Timeout;
  const late = new Promise<T>((resolve) => (timer = setTimeout(() => resolve(fallback), OUTSIDE_MS)));
  return Promise.race([work, late]).finally(() => clearTimeout(timer));
}

interface WishRow {
  match_key: string;
  book_id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
  wanted_by: string[];
  in_club: boolean;
  nominated: boolean;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
  subjects: string[] | null;
  series_name: string | null;
  series_position: number | string | null;
}

const toWish = (r: WishRow): ClubWish => ({
  key: r.match_key,
  bookId: r.book_id,
  title: r.title,
  authors: r.authors,
  coverUrl: r.cover_url,
  pages: r.page_count,
  isbn13: r.isbn13,
  openLibraryId: r.open_library_id,
  genres: r.subjects ?? [],
  series:
    r.series_name && r.series_position != null ? { name: r.series_name, position: Number(r.series_position) } : null,
  wantedBy: r.wanted_by,
  inClub: r.in_club,
  nominated: r.nominated,
});

const seedOf = (w: ClubWish): SeedBook => ({ title: w.title, authors: w.authors, open_library_id: w.openLibraryId });

export interface ClubWishlistRows {
  rows: SuggestionRow[];
  /** Why somebody's list isn't there. */
  note: string | null;
}

export async function loadClubWishlistRows(
  supabase: SupabaseClient,
  userId: string,
  clubId: string,
): Promise<ClubWishlistRows> {
  const [wishes, sharers] = await Promise.all([
    supabase.rpc("club_wishlist_books", { p_club: clubId }).then(({ data, error }) => {
      if (error) throw error;
      return ((data ?? []) as WishRow[]).map(toWish);
    }),
    loadSharers(supabase, clubId),
  ]);
  const others = sharers.filter((s) => s.id !== userId).length;
  if (wishes.length === 0) return { rows: [], note: wishNote([], others) };

  const [ctx, favoriteAuthors] = await Promise.all([
    readerContext(supabase, userId),
    quietly(
      supabase
        .from("profile_pages")
        .select("favorite_authors")
        .eq("user_id", userId)
        .maybeSingle<{ favorite_authors: string[] | null }>()
        .then(({ data }) => data?.favorite_authors ?? []),
      [] as string[],
      "favorite authors",
    ),
  ]);
  const shelf: ShelfBook[] = [
    ...ctx.shelf.map((e) => ({
      title: e.book.title,
      authors: e.book.authors,
      openLibraryId: e.book.open_library_id,
      status: e.status,
      rating: e.rating,
    })),
    // A Top 8 book is one they know, on their shelf or not.
    ...ctx.favorites.map((b) => ({
      title: b.title,
      authors: b.authors,
      openLibraryId: b.open_library_id,
      status: "finished",
      rating: null,
    })),
  ];
  const now = new Date().toISOString();
  const dismissed = new Set(ctx.dismissals.filter((d) => !d.until || d.until > now).map((d) => d.item_key));

  // One question to Open Library: what the loved books and the new ones are about.
  const loved = favouriteBooks(ctx).slice(0, LOVED);
  const fresh = freshWishes(wishes, shelf, dismissed);
  const about = await inTime(
    subjectsByWork([...loved, ...fresh.map(seedOf)].slice(0, LOOKUPS)),
    new Map<string, SubjectProfile>(),
  );
  const catalogGenres = new Map(ctx.shelf.map((e) => [e.book.title, e.book.subjects ?? []]));

  const maxPages = minLength(ctx.taste.maxPages, ctx.learned.maxPages);
  const rows = wishRows({
    viewerId: userId,
    sharers,
    wishes,
    dismissed,
    subjects: new Map(
      fresh.flatMap((w) =>
        w.openLibraryId && about.has(w.openLibraryId) ? [[w.key, about.get(w.openLibraryId)!]] : [],
      ),
    ),
    suits: (s) => withinTaste(s, [...ctx.taste.avoidGenres, ...ctx.learned.avoid], maxPages),
    reader: {
      shelf,
      favoriteAuthors,
      loved: loved.map((b) => ({
        title: b.title,
        // Without Open Library's answer, the genres the catalog keeps still say something.
        profile: about.get(b.open_library_id ?? "") ?? {
          specific: [],
          genres: catalogGenres.get(b.title) ?? [],
          fiction: true,
        },
      })),
      seriesProgress: ctx.seriesProgress,
      mutedAuthors: ctx.muted,
    },
  });
  await inTime(addOutsideRatings(rows), undefined);
  return {
    rows: rows.map((r) => ({ ...r, items: r.items.map((s) => ({ ...s, clubId })) })),
    note: wishNote(rows, others),
  };
}

/** What bringing a list shows of it, for the iPhone (the website's page has the setting at hand). */
export async function loadListPrivacy(supabase: SupabaseClient, userId: string): Promise<string> {
  const { data } = await supabase
    .from("user_settings")
    .select("shelf_visibility")
    .eq("user_id", userId)
    .maybeSingle<{ shelf_visibility: string }>();
  return listPrivacy(data?.shelf_visibility ?? DEFAULT_SETTINGS.shelf_visibility);
}

/** The members who brought a list and are still in the club. */
async function loadSharers(supabase: SupabaseClient, clubId: string): Promise<ClubMember[]> {
  const [shares, members] = await Promise.all([
    supabase.from("club_wishlists").select("user_id").eq("club_id", clubId),
    supabase.from("club_memberships").select(CLUB_MEMBER_COLUMNS).eq("club_id", clubId).order("joined_at"),
  ]);
  const brought = new Set((shares.data ?? []).map((s) => s.user_id as string));
  return ((members.data ?? []) as unknown as { user_id: string; profile: { display_name: string } | null }[])
    .filter((m) => brought.has(m.user_id))
    .map((m) => ({ id: m.user_id, name: m.profile?.display_name ?? "Member" }));
}

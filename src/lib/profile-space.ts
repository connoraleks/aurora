import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { cache } from "react";
import { isCustomized } from "@/domain/app-theme";
import { parseBookplate, type Bookplate } from "@/domain/bookplate";
import { DEFAULT_THEME, backdropBooks, parseBook, parseSpace, parseTheme, type PageTheme, type ProfileSpace, type SpaceBook } from "@/domain/profile-space";
import { DEFAULT_SHELF_LOOK, earnedKeepsakes, parseShelfLook, type Keepsake, type ShelfLook } from "@/domain/shelf-look";
import { DEFAULT_PANELS, cleanNames, parsePrompts, resolvePanels, type PagePanels, type PromptAnswer } from "@/domain/profile-showcase";
import { appLook, type AppLook } from "@/domain/settings";
import { getMySettings } from "@/lib/data";
import { GUESTBOOK_COLUMNS, MY_PAGE_COLUMNS, PAGE_THEME_COLUMNS, SHELF_LOOK_COLUMNS, TOP_BOOK_COLUMNS } from "@/lib/reads";
import { SHOWN_COVER } from "@/lib/shown-book";
import { createClient, getViewer } from "@/lib/supabase/server";

/** Someone's status line, theme, Top 8 and theme book, as the viewer may see them. */
export const getProfileSpace = cache(async (userId: string): Promise<ProfileSpace> => {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("profile_space", { p_user: userId });
  // Couldn't be read, or across a block: a plain page.
  if (error) return parseSpace(null);
  return parseSpace(data);
});

/** Your own shelf style and keepsakes, with the keepsakes your stamps have earned, for the editor. */
async function getMyShelfLook(supabase: SupabaseClient, userId: string): Promise<{ look: ShelfLook; earned: Keepsake[] }> {
  const [settings, stamps] = await Promise.all([
    supabase.from("user_settings").select(SHELF_LOOK_COLUMNS).eq("user_id", userId).maybeSingle(),
    supabase.from("user_achievements").select("key").eq("user_id", userId),
  ]);
  const earned = earnedKeepsakes((loaded(stamps) as { key: string }[]).map((r) => r.key));
  const look = parseShelfLook(loaded(settings));
  // A keepsake only stands while its stamp is held.
  return { look: { ...look, keepsakes: look.keepsakes.filter((k) => earned.includes(k)) }, earned };
}

/** The keepsakes you've earned, for decorating a club's room. None when they can't be read. */
export async function getMyEarnedKeepsakes(): Promise<Keepsake[]> {
  const viewer = await getViewer();
  if (!viewer) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("user_achievements").select("key").eq("user_id", viewer.id);
  return earnedKeepsakes(((data ?? []) as { key: string }[]).map((r) => r.key));
}

/**
 * What a read for the editor found. A read that failed stops the page: shown as empty, it would be
 * saved over what's there.
 */
function loaded<T>(read: { data: T; error: { message: string } | null }): T {
  if (read.error) throw new Error(`Couldn't load your page: ${read.error.message}`);
  return read.data;
}

/**
 * The shelf style and keepsakes your own Library stands on: what other people see on your
 * profile. The plain look when it can't be read.
 */
export async function getMyBookcaseLook(): Promise<ShelfLook> {
  const viewer = await getViewer();
  if (!viewer) return DEFAULT_SHELF_LOOK;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("profile_bookcase", { p_user: viewer.id }).maybeSingle();
  return error ? DEFAULT_SHELF_LOOK : parseShelfLook(data as Record<string, unknown> | null);
}

export interface GuestbookNote {
  id: string;
  body: string;
  created_at: string;
  author: { id: string; username: string; display_name: string; avatar_url: string | null; bookplate: Bookplate | null } | null;
}

/** The newest notes on someone's page; RLS leaves out what the viewer may not see. */
export async function getGuestbook(profileId: string, limit = 30): Promise<GuestbookNote[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("guestbook_entries")
    .select(GUESTBOOK_COLUMNS)
    .eq("profile_id", profileId)
    .order("created_at", { ascending: false })
    .limit(limit);
  if (error) return [];
  type Row = Omit<GuestbookNote, "author"> & { author: (Omit<NonNullable<GuestbookNote["author"]>, "bookplate"> & { bookplate: unknown }) | null };
  return ((data ?? []) as unknown as Row[]).map((n) => ({ ...n, author: n.author && { ...n.author, bookplate: parseBookplate(n.author.bookplate) } }));
}

/** The theme on your own page, and whether it also colors your app; null before you've saved one. */
export async function readPageTheme(supabase: SupabaseClient, userId: string): Promise<{ theme: PageTheme; appWide: boolean } | null> {
  const { data, error } = await supabase.from("profile_pages").select(PAGE_THEME_COLUMNS).eq("user_id", userId).maybeSingle();
  if (error || !data) return null;
  return { theme: parseTheme(data), appWide: data.app_wide };
}

/**
 * Your theme and the books it glows with, in one trip: every page's layout reads them, and asked
 * apart, the books waited for the theme. Null before you've saved a page.
 */
const getMyThemeAndBooks = cache(async (): Promise<{ theme: PageTheme; appWide: boolean; books: SpaceBook[] } | null> => {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("profiles")
    .select(
      `page:profile_pages(${PAGE_THEME_COLUMNS}, theme_book:books(id, title, authors, ${SHOWN_COVER})), top_books(${TOP_BOOK_COLUMNS})`,
    )
    .eq("id", viewer.id)
    .order("position", { referencedTable: "top_books" })
    .maybeSingle();
  if (error) return null;
  const mine = data as unknown as { page: { app_wide: boolean; theme_book: unknown } | null; top_books: { book: unknown }[] } | null;
  if (!mine?.page) return null;
  return {
    theme: parseTheme(mine.page),
    appWide: mine.page.app_wide !== false,
    books: backdropBooks({
      theme: parseTheme(mine.page),
      theme_book: parseBook(mine.page.theme_book),
      top_books: mine.top_books.map((row) => parseBook(row.book)).filter((book) => book !== null),
    }),
  };
});

/**
 * Your theme for your own app: null when it's the app's own look or you switched "Use these
 * colors across the app" off.
 */
export async function getMyAppTheme(): Promise<PageTheme | null> {
  const mine = await getMyThemeAndBooks();
  return mine?.appWide && isCustomized(mine.theme) ? mine.theme : null;
}

/**
 * What your whole app glows with when your theme reaches it: your theme book first, then your Top 8,
 * the same as on your page. Empty with the app's own look, or with no such book.
 */
export async function getMyAppCovers(): Promise<SpaceBook[]> {
  return (await getMyAppTheme()) ? ((await getMyThemeAndBooks())?.books ?? []) : [];
}

/** Your page's settings for the editor. */
export interface MyPage {
  status: { text: string; setAt: string | null; pinned: boolean };
  theme: PageTheme;
  /** "Use these colors across the app": your theme also colors your own Home, Library, Social and You. */
  appWide: boolean;
  /** Night or Paper and the cover glow: your account's, edited with your theme. */
  look: AppLook;
  themeBook: SpaceBook | null;
  themeNote: string;
  topBooks: SpaceBook[];
  /** Books in your library to pick from, most recently touched first. */
  library: SpaceBook[];
  /** Your bookplate, or null when you haven't made one. */
  bookplate: Bookplate | null;
  /** Your shelf style and the keepsakes set out. */
  shelfLook: ShelfLook;
  /** The keepsakes your stamps have earned. */
  keepsakesEarned: Keepsake[];
  panels: PagePanels;
  favoriteAuthors: string[];
  favoriteSeries: string[];
  prompts: PromptAnswer[];
  /** The shelf entry (your copy of the book) whose review is featured. */
  featuredReviewId: string | null;
  featuredShelfId: string | null;
  /** Books you wrote a review for, newest review first. */
  reviewed: (SpaceBook & { entryId: string; rating: number | null; review: string })[];
  /** Your shelves, in your order. */
  shelves: { id: string; name: string; count: number }[];
  /** Every author and series across your library (with repeats), for suggestions. */
  authorNames: string[];
  seriesNames: string[];
}

/** Your page as the editor and Make it yours start from. Throws when any of it can't be read. */
export async function getMyPage(): Promise<MyPage | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const [page, top, library, shelves, plate, shelfLook, settings] = await Promise.all([
    supabase.from("profile_pages").select(`${MY_PAGE_COLUMNS}, theme_book_id`).eq("user_id", viewer.id).maybeSingle(),
    supabase.from("top_books").select(TOP_BOOK_COLUMNS).eq("user_id", viewer.id).order("position"),
    supabase
      .from("user_books")
      .select("id, rating, review, reviewed_at, own_series_name, book:shown_book!inner(id, title, authors, cover_url, series_name)")
      .eq("user_id", viewer.id)
      .order("updated_at", { ascending: false })
      .limit(1000),
    supabase.from("collections").select("id, name, books:collection_books(count)").eq("user_id", viewer.id).order("position").order("created_at"),
    supabase.from("profiles").select("bookplate").eq("id", viewer.id).maybeSingle(),
    getMyShelfLook(supabase, viewer.id),
    getMySettings(),
  ]);
  const p = loaded(page) as {
    status_text: string | null;
    status_set_at: string | null;
    status_pinned: boolean;
    theme_book_id: string | null;
    theme_note: string | null;
    panel_order: string[] | null;
    panels_hidden: string[] | null;
    favorite_authors: string[] | null;
    favorite_series: string[] | null;
    prompts: unknown;
    featured_review_id: string | null;
    featured_collection_id: string | null;
  } & Record<string, unknown> | null;
  type Row = {
    id?: string;
    rating?: number | null;
    review?: string | null;
    reviewed_at?: string | null;
    own_series_name?: string | null;
    book: (SpaceBook & { series_name?: string | null }) | null;
  };
  const books: SpaceBook[] = [];
  const reviewed: (MyPage["reviewed"][number] & { at: string })[] = [];
  const authorNames: string[] = [];
  const seriesNames: string[] = [];
  for (const row of loaded(library) as unknown as Row[]) {
    if (!row.book) continue;
    const { series_name, ...book } = row.book;
    books.push(book);
    authorNames.push(...book.authors);
    const series = row.own_series_name ?? series_name;
    if (series) seriesNames.push(series);
    if (row.id && row.review?.trim()) reviewed.push({ ...book, entryId: row.id, rating: row.rating ?? null, review: row.review, at: row.reviewed_at ?? "" });
  }
  // Removed from your library since, or past the newest thousand: it's still your theme book.
  const themeBookId = p?.theme_book_id;
  const themeBook = themeBookId ? (books.find((b) => b.id === themeBookId) ?? (await getProfileSpace(viewer.id)).theme_book ?? null) : null;
  return {
    status: { text: p?.status_text ?? "", setAt: p?.status_set_at ?? null, pinned: p?.status_pinned ?? false },
    theme: p ? parseTheme(p) : DEFAULT_THEME,
    appWide: (p?.app_wide as boolean | undefined) ?? true,
    look: appLook(settings),
    themeBook,
    themeNote: p?.theme_note ?? "",
    topBooks: (loaded(top) as unknown as Row[])
      .map((r) => r.book)
      .filter((b): b is SpaceBook => !!b),
    library: books,
    bookplate: parseBookplate(loaded(plate)?.bookplate),
    shelfLook: shelfLook.look,
    keepsakesEarned: shelfLook.earned,
    panels: p ? resolvePanels(p.panel_order, p.panels_hidden) : DEFAULT_PANELS,
    favoriteAuthors: cleanNames(p?.favorite_authors ?? []),
    favoriteSeries: cleanNames(p?.favorite_series ?? []),
    prompts: parsePrompts(p?.prompts),
    featuredReviewId: p?.featured_review_id ?? null,
    featuredShelfId: p?.featured_collection_id ?? null,
    reviewed: reviewed.sort((a, b) => b.at.localeCompare(a.at)).map((r) => ({ id: r.id, title: r.title, authors: r.authors, cover_url: r.cover_url, entryId: r.entryId, rating: r.rating, review: r.review })),
    shelves: (loaded(shelves) as unknown as { id: string; name: string; books: { count: number }[] | null }[]).map((c) => ({
      id: c.id,
      name: c.name,
      count: c.books?.[0]?.count ?? 0,
    })),
    authorNames,
    seriesNames,
  };
}

import "server-only";
import { cache } from "react";
import { isCustomized } from "@/domain/app-theme";
import { DEFAULT_THEME, parseSpace, parseTheme, type PageTheme, type ProfileSpace, type SpaceBook } from "@/domain/profile-space";
import { createClient, getViewer } from "@/lib/supabase/server";

/** Someone's status line, theme, Top 8 and theme book, as the viewer may see them. */
export const getProfileSpace = cache(async (userId: string): Promise<ProfileSpace> => {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("profile_space", { p_user: userId });
  // Before the migration is live (or across a block): a plain page.
  if (error) return parseSpace(null);
  return parseSpace(data);
});

export interface GuestbookNote {
  id: string;
  body: string;
  created_at: string;
  author: { id: string; username: string; display_name: string; avatar_url: string | null } | null;
}

/** The newest notes on someone's page; RLS leaves out what the viewer may not see. */
export async function getGuestbook(profileId: string, limit = 30): Promise<GuestbookNote[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("guestbook_entries")
    .select("id, body, created_at, author:profiles!guestbook_entries_author_id_fkey(id, username, display_name, avatar_url)")
    .eq("profile_id", profileId)
    .order("created_at", { ascending: false })
    .limit(limit);
  if (error) return [];
  return (data ?? []) as unknown as GuestbookNote[];
}

const THEME_COLUMNS = "backdrop, accent, heading_font, accent_color, backdrop_color, app_wide";

/**
 * Your theme for your own app: null when it's the app's own look or you switched "Use it
 * across the app" off (or before the migration is live). One small read, beside the others
 * the app's layout makes on every page.
 */
export const getMyAppTheme = cache(async (): Promise<PageTheme | null> => {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const { data, error } = await supabase.from("profile_pages").select(THEME_COLUMNS).eq("user_id", viewer.id).maybeSingle();
  if (error || !data || (data as { app_wide?: boolean }).app_wide === false) return null;
  const theme = parseTheme(data);
  return isCustomized(theme) ? theme : null;
});

/** Your page's settings for the editor. */
export interface MyPage {
  status: { text: string; setAt: string | null; pinned: boolean };
  theme: PageTheme;
  /** "Use it across the app": your theme also colors your own Home, Library, Social and You. */
  appWide: boolean;
  themeBookId: string | null;
  themeNote: string;
  topBooks: SpaceBook[];
  /** Books in your library to pick from, most recently touched first. */
  library: SpaceBook[];
}

export async function getMyPage(): Promise<MyPage | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const supabase = await createClient();
  const [page, top, library] = await Promise.all([
    supabase
      .from("profile_pages")
      .select(`status_text, status_set_at, status_pinned, theme_book_id, theme_note, ${THEME_COLUMNS}`)
      .eq("user_id", viewer.id)
      .maybeSingle(),
    supabase.from("top_books").select("position, book:books(id, title, authors, cover_url)").eq("user_id", viewer.id).order("position"),
    supabase
      .from("user_books")
      .select("cover_url, book:books!inner(id, title, authors, cover_url)")
      .eq("user_id", viewer.id)
      .order("updated_at", { ascending: false })
      .limit(1000),
  ]);
  const p = page.data as {
    status_text: string | null;
    status_set_at: string | null;
    status_pinned: boolean;
    theme_book_id: string | null;
    theme_note: string | null;
  } & Record<string, unknown> | null;
  type Row = { cover_url?: string | null; book: SpaceBook | null };
  const own = new Map<string, string | null>();
  const books: SpaceBook[] = [];
  for (const row of (library.data ?? []) as unknown as Row[]) {
    if (!row.book) continue;
    own.set(row.book.id, row.cover_url ?? null);
    books.push({ ...row.book, cover_url: row.cover_url ?? row.book.cover_url });
  }
  return {
    status: { text: p?.status_text ?? "", setAt: p?.status_set_at ?? null, pinned: p?.status_pinned ?? false },
    theme: p ? parseTheme(p) : DEFAULT_THEME,
    appWide: (p?.app_wide as boolean | undefined) ?? true,
    themeBookId: p?.theme_book_id ?? null,
    themeNote: p?.theme_note ?? "",
    topBooks: ((top.data ?? []) as unknown as Row[])
      .map((r) => r.book)
      .filter((b): b is SpaceBook => !!b)
      .map((b) => ({ ...b, cover_url: own.get(b.id) ?? b.cover_url })),
    library: books,
  };
}

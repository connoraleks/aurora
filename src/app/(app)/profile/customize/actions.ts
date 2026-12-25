"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { ACCENTS, BACKDROPS, CARD_STYLES, HEADING_FONTS, STATUS_MAX, THEME_NOTE_MAX, TOP_BOOKS_MAX, cleanLine } from "@/domain/profile-space";
import { FAVORITES_MAX, PANELS, PROMPTS, PROMPTS_MAX, cleanNames, panelsToStore, parsePrompts, resolvePanels } from "@/domain/profile-showcase";
import { BOOKPLATE_FRAMES, BOOKPLATE_INKS, BOOKPLATE_MOTIFS, bookplateProblem, bookplateToStore, type Bookplate } from "@/domain/bookplate";
import { MAX_GENRES, parseGenres } from "@/domain/settings";
import { appLookSchema } from "@/domain/settings-schema";
import { KEEPSAKES, SHELF_BACKS, SHELF_STYLES, shelfLookToStore } from "@/domain/shelf-look";
import { refreshBookplatePicture } from "@/lib/profile-picture";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface PageFormState {
  error?: string;
  saved?: number;
}

const hex = z
  .string()
  .regex(/^#[0-9a-fA-F]{6}$/, "Pick a color.")
  .transform((v) => v.toLowerCase())
  .nullable();

const pageSchema = z.object({
  status: z.string().max(400),
  pinned: z.boolean(),
  backdrop: z.enum([...BACKDROPS, "custom"]),
  accent: z.enum([...ACCENTS, "custom"]),
  font: z.enum(HEADING_FONTS),
  accentColor: hex,
  backdropColor: hex,
  /** Your cards; left out before that migration is live. */
  cards: z.object({ style: z.enum(CARD_STYLES), color: hex }).optional(),
  appWide: z.boolean(),
  /** Night or Paper and the cover glow (your account's settings); left out when they didn't change. */
  look: appLookSchema.optional(),
  themeBookId: z.union([z.literal(""), z.uuid()]),
  themeNote: z.string().max(1000),
  topBooks: z.array(z.uuid()).max(TOP_BOOKS_MAX, `Pick up to ${TOP_BOOKS_MAX} books.`),
  /** Your bookplate, or null for none; left out before that migration is live. */
  bookplate: z
    .object({
      frame: z.enum(BOOKPLATE_FRAMES),
      ink: z.enum(BOOKPLATE_INKS),
      motif: z.enum(BOOKPLATE_MOTIFS as [string, ...string[]]).nullable(),
      initials: z.string().max(12),
    })
    .nullable()
    .optional(),
  /** Shelf style, its back and keepsakes; left out before that migration is live (the back before its own is). */
  shelfLook: z.object({ shelf: z.enum(SHELF_STYLES), back: z.enum(SHELF_BACKS).optional(), keepsakes: z.array(z.enum(KEEPSAKES)).max(KEEPSAKES.length) }).optional(),
  /** Showcases and favorites; left out before that migration is live. */
  showcase: z
    .object({
      panelOrder: z.array(z.enum(PANELS)).max(PANELS.length),
      panelsHidden: z.array(z.enum(PANELS)).max(PANELS.length),
      favoriteAuthors: z.array(z.string().max(200)).max(FAVORITES_MAX, `Pick up to ${FAVORITES_MAX} authors.`),
      favoriteSeries: z.array(z.string().max(200)).max(FAVORITES_MAX, `Pick up to ${FAVORITES_MAX} series.`),
      favoriteGenres: z.array(z.string().max(100)).max(MAX_GENRES, `Pick up to ${MAX_GENRES} genres.`),
      prompts: z
        .array(z.object({ key: z.enum(PROMPTS.map((p) => p.key) as [string, ...string[]]), answer: z.string().max(1000) }))
        .max(PROMPTS_MAX, `Answer up to ${PROMPTS_MAX} questions.`),
      featuredReviewId: z.union([z.literal(""), z.uuid()]),
      featuredShelfId: z.union([z.literal(""), z.uuid()]),
    })
    .optional(),
});

export type PageInput = z.input<typeof pageSchema>;

/** Saves everything on the Customize your page screen at once. */
export async function savePageAction(input: PageInput): Promise<PageFormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in first." };
  const parsed = pageSchema.safeParse(input);
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Couldn't save your page." };
  const p = parsed.data;
  if ((p.accent === "custom" && !p.accentColor) || (p.backdrop === "custom" && !p.backdropColor) || (p.cards?.style === "custom" && !p.cards.color)) return { error: "Pick a color." };
  const bookplate = p.bookplate as Bookplate | null | undefined;
  const problem = bookplateProblem(bookplate ?? null);
  if (problem) return { error: problem };
  const status = cleanLine(p.status, STATUS_MAX);
  const supabase = await createClient();
  // Keepsakes come with stamps: only ones you've earned can be set out.
  let shelfLook: { bookcase_shelf: string; bookcase_back?: string; bookcase_keepsakes: string[] } | null = null;
  if (p.shelfLook) {
    const stamps = p.shelfLook.keepsakes.length
      ? await supabase.from("user_achievements").select("key").eq("user_id", viewer.id)
      : { data: [], error: null };
    if (stamps.error) return { error: "Couldn't save your page. Try again." };
    const parsedLook = shelfLookToStore(p.shelfLook, ((stamps.data ?? []) as { key: string }[]).map((r) => r.key));
    if ("error" in parsedLook) return { error: parsedLook.error };
    shelfLook = parsedLook;
  }
  const panels = p.showcase ? panelsToStore(resolvePanels(p.showcase.panelOrder, p.showcase.panelsHidden)) : null;
  const showcase = p.showcase && panels
    ? {
        panel_order: panels.order,
        panels_hidden: panels.hidden,
        favorite_authors: cleanNames(p.showcase.favoriteAuthors),
        favorite_series: cleanNames(p.showcase.favoriteSeries),
        prompts: parsePrompts(p.showcase.prompts),
        featured_review_id: p.showcase.featuredReviewId || null,
        featured_collection_id: p.showcase.featuredShelfId || null,
      }
    : {};
  // Favorite genres and the bookplate live on your profile (Settings edits the same genres).
  const profile = {
    ...(p.showcase ? { favorite_genres: parseGenres(p.showcase.favoriteGenres) } : {}),
    ...(bookplate !== undefined ? { bookplate: bookplateToStore(bookplate) } : {}),
  };
  // One write: both live on your settings row.
  const settings = { ...shelfLook, ...p.look };
  const [page, top, mine, saved] = await Promise.all([
    supabase.from("profile_pages").upsert(
      {
        user_id: viewer.id,
        ...showcase,
        status_text: status || null,
        status_pinned: !!status && p.pinned,
        backdrop: p.backdrop,
        accent: p.accent,
        heading_font: p.font,
        accent_color: p.accent === "custom" ? p.accentColor : null,
        backdrop_color: p.backdrop === "custom" ? p.backdropColor : null,
        ...(p.cards ? { card_style: p.cards.style, card_color: p.cards.style === "custom" ? p.cards.color : null } : {}),
        app_wide: p.appWide,
        theme_book_id: p.themeBookId || null,
        theme_note: p.themeBookId ? cleanLine(p.themeNote, THEME_NOTE_MAX) || null : null,
      },
      { onConflict: "user_id" },
    ),
    supabase.rpc("set_top_books", { p_books: p.topBooks }),
    Object.keys(profile).length ? supabase.from("profiles").update(profile).eq("id", viewer.id) : null,
    Object.keys(settings).length ? supabase.from("user_settings").upsert({ user_id: viewer.id, ...settings }, { onConflict: "user_id" }) : null,
  ]);
  if (page.error || top.error || mine?.error || saved?.error) return { error: "Couldn't save your page. Try again." };
  // Your picture is a copy of the bookplate when you chose to use it: keep the two the same.
  if (bookplate !== undefined) await refreshBookplatePicture(supabase, viewer.id);
  // Your theme can color every screen of your app, so refresh them all.
  revalidatePath("/", "layout");
  return { saved: Date.now() };
}

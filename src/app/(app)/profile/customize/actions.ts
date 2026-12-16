"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { ACCENTS, BACKDROPS, HEADING_FONTS, STATUS_MAX, THEME_NOTE_MAX, TOP_BOOKS_MAX, cleanLine } from "@/domain/profile-space";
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
  appWide: z.boolean(),
  themeBookId: z.union([z.literal(""), z.uuid()]),
  themeNote: z.string().max(1000),
  topBooks: z.array(z.uuid()).max(TOP_BOOKS_MAX, `Pick up to ${TOP_BOOKS_MAX} books.`),
});

export type PageInput = z.input<typeof pageSchema>;

/** Saves everything on the Customize your page screen at once. */
export async function savePageAction(input: PageInput): Promise<PageFormState> {
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in first." };
  const parsed = pageSchema.safeParse(input);
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Couldn't save your page." };
  const p = parsed.data;
  if ((p.accent === "custom" && !p.accentColor) || (p.backdrop === "custom" && !p.backdropColor)) return { error: "Pick a color." };
  const status = cleanLine(p.status, STATUS_MAX);
  const supabase = await createClient();
  const [page, top] = await Promise.all([
    supabase.from("profile_pages").upsert(
      {
        user_id: viewer.id,
        status_text: status || null,
        status_pinned: !!status && p.pinned,
        backdrop: p.backdrop,
        accent: p.accent,
        heading_font: p.font,
        accent_color: p.accent === "custom" ? p.accentColor : null,
        backdrop_color: p.backdrop === "custom" ? p.backdropColor : null,
        app_wide: p.appWide,
        theme_book_id: p.themeBookId || null,
        theme_note: p.themeBookId ? cleanLine(p.themeNote, THEME_NOTE_MAX) || null : null,
      },
      { onConflict: "user_id" },
    ),
    supabase.rpc("set_top_books", { p_books: p.topBooks }),
  ]);
  if (page.error || top.error) return { error: "Couldn't save your page. Try again." };
  // Your theme can color every screen of your app, so refresh them all.
  revalidatePath("/", "layout");
  return { saved: Date.now() };
}

"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { ACCENTS, BACKDROPS, HEADING_FONTS, STATUS_MAX, THEME_NOTE_MAX, TOP_BOOKS_MAX, cleanLine } from "@/domain/profile-space";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface PageFormState {
  error?: string;
  saved?: number;
}

const pageSchema = z.object({
  status: z.string().max(400),
  pinned: z.boolean(),
  backdrop: z.enum(BACKDROPS),
  accent: z.enum(ACCENTS),
  font: z.enum(HEADING_FONTS),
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
        theme_book_id: p.themeBookId || null,
        theme_note: p.themeBookId ? cleanLine(p.themeNote, THEME_NOTE_MAX) || null : null,
      },
      { onConflict: "user_id" },
    ),
    supabase.rpc("set_top_books", { p_books: p.topBooks }),
  ]);
  if (page.error || top.error) return { error: "Couldn't save your page. Try again." };
  revalidatePath("/people/[username]", "page");
  revalidatePath("/profile/customize");
  return { saved: Date.now() };
}

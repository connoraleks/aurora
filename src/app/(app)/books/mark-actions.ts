"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { MARK_NOTE_MAX, cleanMarkNote, nextChangeTime } from "@/domain/marks";
import { formatCount } from "@/domain/words";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface MarkNoteState {
  error?: string;
  /** Changes on every save, so the editor can close. */
  saved?: number;
}

const noteSchema = z.object({
  markId: z.uuid(),
  bookId: z.uuid(),
  note: z.string().max(MARK_NOTE_MAX * 2),
});

/**
 * Change one of your highlights. The change is stamped after the last one, so it wins over
 * what a phone already had; the phone picks it up the next time the app comes forward.
 * Row level security keeps this to your own highlights.
 */
async function change(markId: string, patch: (at: string) => Record<string, unknown>): Promise<boolean> {
  const [supabase, viewer] = await Promise.all([createClient(), getViewer()]);
  if (!viewer) return false;
  const { data: row } = await supabase.from("annotations").select("updated_at").eq("id", markId).is("deleted_at", null).maybeSingle<{ updated_at: string }>();
  if (!row) return false;
  const at = nextChangeTime(row.updated_at);
  const { error } = await supabase.from("annotations").update({ ...patch(at), updated_at: at }).eq("id", markId);
  return !error;
}

/** Add, change or clear the note on one of your highlights. */
export async function saveMarkNoteAction(_prev: MarkNoteState, formData: FormData): Promise<MarkNoteState> {
  const parsed = noteSchema.safeParse({ markId: formData.get("markId"), bookId: formData.get("bookId"), note: formData.get("note") ?? "" });
  if (!parsed.success) return { error: "Check the note and try again." };
  const p = parsed.data;
  if (Array.from(p.note.trim()).length > MARK_NOTE_MAX) return { error: `Notes can be ${formatCount(MARK_NOTE_MAX)} characters at most.` };
  const ok = await change(p.markId, () => ({ note: cleanMarkNote(p.note) }));
  if (!ok) return { error: "Couldn't save the note. Try again." };
  revalidatePath(`/books/${p.bookId}`);
  return { saved: Date.now() };
}

const idSchema = z.object({ markId: z.uuid(), bookId: z.uuid() });

/** Remove one of your highlights, here and in the reader on every device. */
export async function removeMarkAction(formData: FormData) {
  const p = idSchema.parse({ markId: formData.get("markId"), bookId: formData.get("bookId") });
  await change(p.markId, (at) => ({ deleted_at: at }));
  revalidatePath(`/books/${p.bookId}`);
}

"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import type { Saved } from "@/components/ui/save-form";
import { dismissedNote } from "@/domain/discovery";
import { GENRES } from "@/domain/genres";
import { DIDNT_SAVE } from "@/domain/shelve";
import { candidateSchema, upsertCandidate } from "@/lib/catalog-add";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

const GENRE_SLUGS = GENRES.map((g) => g.slug) as [string, ...string[]];

/** The catalog id for a suggestion: the one it came with, else found or created from its details. */
async function bookIdFor(formData: FormData): Promise<string | null> {
  const id = z.uuid().safeParse(formData.get("bookId"));
  if (id.success) return id.data;
  let json: unknown;
  try {
    json = JSON.parse(String(formData.get("candidate") ?? ""));
  } catch {
    return null;
  }
  const c = candidateSchema.safeParse(json);
  if (!c.success) return null;
  return upsertCandidate(await createClient(), c.data);
}

/** The pages that show suggestions, and the ones that show the shelf they go on. */
function refreshSuggestions({ shelf = true } = {}) {
  revalidatePath("/shelf/discover");
  revalidatePath("/(app)/shelf/discover/awards/[award]", "page");
  if (shelf) revalidatePath("/shelf");
  revalidatePath("/home");
  revalidatePath("/(app)/clubs/[clubId]/wishlists", "page");
}

/**
 * "Want to read": puts the suggestion on the reader's shelf. From a club's Wishlists page it
 * goes on the list they brought there too, when that's a shelf of their own.
 */
export async function wantToReadAction(formData: FormData) {
  const bookId = await addToWantToReadAction(formData);
  const clubId = z.uuid().safeParse(formData.get("clubId"));
  if (!bookId || !clubId.success) return;
  const supabase = await createClient();
  await supabase.rpc("put_on_club_wishlist", { p_club: clubId.data, p_book: bookId });
  revalidatePath(`/clubs/${clubId.data}`);
}

/** The same from Search, which needs the book's id for what the row offers next. */
export async function addToWantToReadAction(formData: FormData): Promise<string | null> {
  const viewer = await getViewer();
  if (!viewer) return null;
  const bookId = await bookIdFor(formData);
  if (!bookId) return null;
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count").eq("id", bookId).maybeSingle();
  const { data: added } = await supabase
    .from("user_books")
    .upsert(
      { book_id: bookId, status: "want_to_read", total_pages: book?.page_count ?? null },
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    )
    .select("id");
  refreshSuggestions();
  if (added?.length) await trackUsage("Book.added", { "Book.status": "want_to_read", "Book.via": "discover", "Book.kind": "book" });
  return bookId;
}

const dismissSchema = z.object({
  key: z
    .string()
    .regex(/^(ol|tx):/)
    .max(300),
  title: z.string().max(500),
  authors: z.array(z.string().max(200)).max(10),
  mode: z.enum(["never", "later"]).default("never"),
  reason: z.enum(["genre", "length", "author"]).nullable().default(null),
  genres: z.array(z.string()).max(20).default([]),
  pages: z.coerce.number().int().min(1).max(20_000).nullable().default(null),
});

const MONTH_MS = 30 * 86_400_000;

/**
 * "Not for me". Not interested: the suggestion never comes back, and two from one author
 * mute them. Not now: it's hidden for a month, and doesn't count against the author.
 * A reason teaches Discover more: "Not my kind of book" counts against its genres, "Too
 * long" sets a length limit, and "Not this author" mutes the author straight away.
 */
export async function dismissSuggestionAction(formData: FormData): Promise<Saved<string>> {
  let authors: unknown = [];
  try {
    authors = JSON.parse(String(formData.get("authors") ?? "[]"));
  } catch {
    authors = [];
  }
  const parsed = dismissSchema.safeParse({
    key: formData.get("key"),
    title: formData.get("title") ?? "",
    authors,
    mode: formData.get("mode") || undefined,
    reason: formData.get("reason") || null,
    genres: formData.getAll("genre").map(String),
    pages: formData.get("pages") || null,
  });
  if (!parsed.success) return { error: DIDNT_SAVE };
  const supabase = await createClient();
  const { error } = await supabase.from("discovery_dismissals").upsert(
    {
      item_key: parsed.data.key,
      title: parsed.data.title || null,
      authors: parsed.data.authors,
      until: parsed.data.mode === "later" ? new Date(Date.now() + MONTH_MS).toISOString() : null,
      reason: parsed.data.mode === "later" ? null : parsed.data.reason,
      genres: parsed.data.genres.filter((g) => GENRE_SLUGS.includes(g)).slice(0, 6),
      pages: parsed.data.pages,
    },
    { onConflict: "user_id,item_key" },
  );
  if (error) return { error: DIDNT_SAVE };
  refreshSuggestions({ shelf: false });
  const { mode, reason, pages, authors: by } = parsed.data;
  return { note: dismissedNote({ later: mode === "later", reason, pages, author: by[0] }), undo: parsed.data.key };
}

/** Undo after "Not for me": the suggestion may come back, and teaches Discover nothing. */
export async function undoDismissAction(key: string): Promise<{ error?: string }> {
  const parsed = dismissSchema.shape.key.safeParse(key);
  if (!parsed.success) return { error: DIDNT_SAVE };
  const supabase = await createClient();
  // The rules let a reader delete only their own.
  const { error } = await supabase.from("discovery_dismissals").delete().eq("item_key", parsed.data);
  if (error) return { error: DIDNT_SAVE };
  refreshSuggestions({ shelf: false });
  return {};
}

/** "Already read it": logs it as read a while ago (no date, no reading time), then asks for a rating. */
export async function alreadyReadAction(formData: FormData) {
  const viewer = await getViewer();
  if (!viewer) return;
  const bookId = await bookIdFor(formData);
  if (!bookId) return;
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count").eq("id", bookId).maybeSingle();
  // Shelved first, then finished through finish_book_earlier like every other past read.
  const { data: added } = await supabase
    .from("user_books")
    .upsert(
      { book_id: bookId, status: "want_to_read", total_pages: book?.page_count ?? null },
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    )
    .select("id");
  const { data: shelf } = await supabase
    .from("user_books")
    .select("id, status")
    .eq("user_id", viewer.id)
    .eq("book_id", bookId)
    .maybeSingle();
  if (shelf && shelf.status !== "finished") {
    await supabase.rpc("finish_book_earlier", { p_user_book: shelf.id, p_finished_on: null });
  }
  refreshSuggestions();
  if (added?.length) await trackUsage("Book.added", { "Book.status": "finished", "Book.via": "discover", "Book.kind": "book" });
  redirect(`/books/${bookId}?rate=1#review`);
}

/** "Start reading" for a book already on the reader's want-to-read list. */
export async function startReadingAction(formData: FormData) {
  const viewer = await getViewer();
  if (!viewer) return;
  const bookId = z.uuid().safeParse(formData.get("bookId"));
  if (!bookId.success) return;
  const supabase = await createClient();
  await supabase
    .from("user_books")
    .update({ status: "reading" })
    .eq("user_id", viewer.id)
    .eq("book_id", bookId.data)
    .eq("status", "want_to_read");
  refreshSuggestions();
  redirect(`/books/${bookId.data}`);
}

/**
 * "Reading it now?" beside a book just added from Search: moves it from Want to read to Reading
 * now and stays where you are. True once it's there.
 */
export async function readingItNowAction(id: string): Promise<boolean> {
  const viewer = await getViewer();
  const bookId = z.uuid().safeParse(id);
  if (!viewer || !bookId.success) return false;
  const supabase = await createClient();
  const { data } = await supabase
    .from("user_books")
    .update({ status: "reading" })
    .eq("user_id", viewer.id)
    .eq("book_id", bookId.data)
    .eq("status", "want_to_read")
    .select("id");
  refreshSuggestions();
  return !!data?.length;
}

export interface SuggestState {
  ok?: string;
  error?: string;
}

/** "Suggest to a club": nominates the book in that club's open round. */
export async function suggestToClubAction(_prev: SuggestState, formData: FormData): Promise<SuggestState> {
  const roundId = z.uuid().safeParse(formData.get("roundId"));
  if (!roundId.success) return { error: "Pick a club." };
  const bookId = await bookIdFor(formData);
  if (!bookId) return { error: "Couldn't add that book." };
  const supabase = await createClient();
  const { error } = await supabase
    .from("round_nominations")
    .insert({ round_id: roundId.data, book_id: bookId, pitch: z.uuid().safeParse(formData.get("clubId")).success ? "From our wishlists" : "Found in Discover" });
  if (error) {
    return {
      error:
        error.code === "23505"
          ? "Already nominated."
          : error.message.includes("all your nominations")
            ? "You've used all your nominations."
            : "Nominations are closed.",
    };
  }
  const club = String(formData.get("clubName") ?? "").slice(0, 120);
  return { ok: club ? `Nominated in ${club}.` : "Nominated." };
}

const tasteSchema = z.object({
  genres: z.array(z.enum(GENRE_SLUGS)).max(12),
  avoidGenres: z.array(z.enum(GENRE_SLUGS)).max(12),
  maxPages: z.union([z.literal(""), z.coerce.number().int().min(100).max(3000)]),
  loved: z
    .array(
      candidateSchema
        .partial()
        .required({ title: true, authors: true })
        .transform((c) => ({
          title: c.title,
          subtitle: c.subtitle ?? null,
          authors: c.authors,
          coverUrl: c.coverUrl ?? null,
          publishedYear: c.publishedYear ?? null,
          pageCount: c.pageCount ?? null,
          isbn13: c.isbn13 ?? null,
          openLibraryId: c.openLibraryId ?? null,
          googleBooksId: c.googleBooksId ?? null,
        })),
    )
    .max(12),
});

export interface TasteState {
  error?: string;
}

/** "Tune your picks": saves favourite genres, genres to skip, a length limit and loved books. */
export async function saveTasteAction(_prev: TasteState, formData: FormData): Promise<TasteState> {
  let loved: unknown = [];
  try {
    loved = JSON.parse(String(formData.get("loved") ?? "[]"));
  } catch {
    loved = [];
  }
  const genres = formData.getAll("genres").map(String);
  const parsed = tasteSchema.safeParse({
    genres,
    avoidGenres: formData
      .getAll("avoidGenres")
      .map(String)
      .filter((g) => !genres.includes(g)),
    maxPages: formData.get("maxPages") ?? "",
    loved,
  });
  if (!parsed.success) return { error: "Check your picks and try again." };
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to save." };
  const supabase = await createClient();
  const { error } = await supabase.from("reader_tastes").upsert(
    {
      user_id: viewer.id,
      genres: parsed.data.genres,
      avoid_genres: parsed.data.avoidGenres,
      max_pages: parsed.data.maxPages === "" ? null : parsed.data.maxPages,
      loved: parsed.data.loved,
    },
    { onConflict: "user_id" },
  );
  if (error) return { error: "Couldn't save your picks." };
  revalidatePath("/shelf/discover");
  revalidatePath("/home");
  redirect("/shelf/discover");
}

/** Opens a suggestion's book page, adding it to the catalog first if it's new to Book Worms. */
export async function openSuggestionAction(formData: FormData) {
  const bookId = await bookIdFor(formData);
  if (!bookId) return;
  redirect(`/books/${bookId}`);
}

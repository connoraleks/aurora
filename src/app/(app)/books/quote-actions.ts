"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { postProblem } from "@/domain/discussion";
import { NOTE_MAX, cleanQuote, quoteCommentBody, quoteProblem, resolvePlace } from "@/domain/quotes";
import { getBookChapters } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface QuoteFormState {
  error?: string;
  /** Changes on every save, so the form can clear itself and close. */
  saved?: number;
}

const blankOr = <T extends z.ZodType>(schema: T) => z.union([z.literal(""), schema]).transform((v) => (v === "" ? null : (v as z.infer<T>)));

const saveSchema = z.object({
  quoteId: blankOr(z.uuid()),
  bookId: z.uuid(),
  body: z.string().max(20_000),
  note: z.string().trim().max(NOTE_MAX, `Notes can be ${NOTE_MAX} characters at most.`),
  percent: blankOr(z.coerce.number().min(0).max(100)),
  page: blankOr(z.coerce.number().int().min(1).max(50_000)),
  chapter: blankOr(z.coerce.number().int().min(0)),
  onlyMe: z.enum(["on", ""]).default(""),
});

function refresh(bookId: string) {
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/people/[username]", "page");
}

/** Save a new quote, or the edits to one of yours. */
export async function saveQuoteAction(_prev: QuoteFormState, formData: FormData): Promise<QuoteFormState> {
  const parsed = saveSchema.safeParse({
    quoteId: formData.get("quoteId") ?? "",
    bookId: formData.get("bookId"),
    body: formData.get("body") ?? "",
    note: formData.get("note") ?? "",
    percent: formData.get("percent") ?? "",
    page: formData.get("page") ?? "",
    chapter: formData.get("chapter") ?? "",
    onlyMe: formData.get("onlyMe") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the quote and try again." };
  const p = parsed.data;
  const [supabase, viewer] = await Promise.all([createClient(), getViewer()]);
  if (!viewer) return { error: "Sign in to save quotes." };
  const [{ data: book }, { data: shelf }, chapterData] = await Promise.all([
    supabase.from("books").select("page_count").eq("id", p.bookId).maybeSingle<{ page_count: number | null }>(),
    supabase.from("user_books").select("total_pages").eq("book_id", p.bookId).eq("user_id", viewer.id).maybeSingle<{ total_pages: number | null }>(),
    getBookChapters(p.bookId),
  ]);
  if (!book) return { error: "That book is gone." };

  const body = cleanQuote(p.body);
  const visibility = p.onlyMe === "on" ? "private" : "shelf";
  const place = resolvePlace({
    percent: p.percent,
    page: p.page,
    totalPages: shelf?.total_pages ?? book.page_count,
    chapter: p.chapter == null ? null : (chapterData.chapters[p.chapter] ?? null),
  });
  const problem = quoteProblem(body, place.percent, visibility);
  if (problem) return { error: problem };

  const row = { body, note: p.note || null, percent: place.percent, place_label: place.label, visibility };
  const { error } = p.quoteId
    ? await supabase.from("quotes").update(row).eq("id", p.quoteId)
    : await supabase.from("quotes").insert({ ...row, book_id: p.bookId, source: "manual" });
  if (error) {
    // The 100-a-book cap says so in plain words (quotes_guard).
    return { error: error.code === "23514" && /100 quotes/.test(error.message) ? error.message : "Couldn't save the quote. Try again." };
  }
  refresh(p.bookId);
  return { saved: Date.now() };
}

const idSchema = z.object({ quoteId: z.uuid(), bookId: z.uuid() });

export async function deleteQuoteAction(formData: FormData) {
  const p = idSchema.parse({ quoteId: formData.get("quoteId"), bookId: formData.get("bookId") });
  const supabase = await createClient();
  await supabase.from("quotes").delete().eq("id", p.quoteId);
  refresh(p.bookId);
}

export interface PinState {
  error?: string;
}

/** Pin a quote to the top of your profile (three at most), or take it down. */
export async function pinQuoteAction(_prev: PinState, formData: FormData): Promise<PinState> {
  const p = idSchema.extend({ pin: z.enum(["on", "off"]) }).parse({
    quoteId: formData.get("quoteId"),
    bookId: formData.get("bookId"),
    pin: formData.get("pin"),
  });
  const supabase = await createClient();
  const { error } = await supabase
    .from("quotes")
    .update({ pinned_at: p.pin === "on" ? new Date().toISOString() : null })
    .eq("id", p.quoteId);
  if (error) {
    return { error: error.code === "23514" ? "Three quotes can be pinned. Unpin one first." : "Couldn't change that. Try again." };
  }
  refresh(p.bookId);
  return {};
}

export interface PostQuoteState {
  error?: string;
  /** The discussion the quote went to. */
  posted?: { clubId: string; clubBookId: string };
}

const postSchema = z.object({ quoteId: z.uuid(), clubBookId: z.uuid() });

/**
 * Post one of your quotes to a club's discussion of the book, at the quote's place, so
 * members who haven't read that far don't see it. The post is an ordinary comment: the
 * comments policies decide who may post, and it can be edited or deleted like any other.
 */
export async function postQuoteToClubAction(_prev: PostQuoteState, formData: FormData): Promise<PostQuoteState> {
  const parsed = postSchema.safeParse({ quoteId: formData.get("quoteId"), clubBookId: formData.get("clubBookId") });
  if (!parsed.success) return { error: "Couldn't post that. Try again." };
  const p = parsed.data;
  const [supabase, viewer] = await Promise.all([createClient(), getViewer()]);
  if (!viewer) return { error: "Sign in to post quotes." };
  const [{ data: quote }, { data: clubBook }] = await Promise.all([
    supabase
      .from("quotes")
      .select("body, note, percent, place_label, book_id")
      .eq("id", p.quoteId)
      .eq("user_id", viewer.id)
      .maybeSingle<{ body: string; note: string | null; percent: number | null; place_label: string | null; book_id: string }>(),
    // RLS limits club_books to clubs the viewer belongs to.
    supabase.from("club_books").select("id, club_id, book_id").eq("id", p.clubBookId).maybeSingle<{ id: string; club_id: string; book_id: string }>(),
  ]);
  if (!quote) return { error: "That quote is gone." };
  if (!clubBook || clubBook.book_id !== quote.book_id) return { error: "That club isn't reading this book." };
  if (quote.percent == null) return { error: "Say where in the book the quote is first, so the club's spoiler shield knows who can see it." };

  const { error } = await supabase.from("comments").insert({
    club_book_id: clubBook.id,
    parent_id: null,
    body: quoteCommentBody(quote.body, quote.note),
    anchor_percent: Math.round(quote.percent * 100) / 100,
    anchor_label: quote.place_label,
  });
  if (error) return { error: postProblem(error.code) };
  revalidatePath(`/clubs/${clubBook.club_id}/books/${clubBook.id}`);
  return { posted: { clubId: clubBook.club_id, clubBookId: clubBook.id } };
}

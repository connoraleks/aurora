"use server";

import { refresh, revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { audioFromPercent, chapterAt, percentFromAudio, percentFromChapterTime, sameAudioEdition } from "@/domain/chapters";
import { parseDuration, parseProgressEntry, type ProgressEntry, type ProgressMode, percentText, type ReadingFormat } from "@/domain/progress";
import { parseMinutes } from "@/domain/reading-timer";
import { MAX_MOODS, MOODS, PACES } from "@/domain/reviews";
import type { BookCandidate } from "@/domain/book-search";
import type { SpaceBook } from "@/domain/profile-space";
import { COMIC_KINDS, SERIES_ADD_STATUSES, seriesAddedMessage } from "@/domain/comics";
import { genre } from "@/domain/genres";
import { seriesEdit, type SeriesSource } from "@/domain/series-shelf";
import { candidateSchema, httpsOrNull, upsertCandidate } from "@/lib/catalog-add";
import { getBookChapters } from "@/lib/data";
import { addComicIssue, addSeries, catchUpSeries } from "@/lib/comics";
import { MetronError } from "@/lib/metron";
import { RATE_LIMITED_MESSAGE, withinRateLimit } from "@/lib/rate-limit";
import { BOOK_CARD_COLUMNS } from "@/lib/reads";
import { safeNextPath } from "@/lib/safe-next";
import { createClient, getViewer } from "@/lib/supabase/server";
import type { Saved } from "@/components/ui/save-form";
import { FORMATS } from "@/domain/settings";
import { DIDNT_REMOVE, DIDNT_SAVE, movedNotice, type ShelfUndo } from "@/domain/shelve";
import { BOOK_VIA, PROGRESS_FORMATS, fromList } from "@/domain/usage-stats";
import { trackUsage } from "@/lib/usage-stats";

export interface FormState {
  error?: string;
  ok?: string;
}

/** A log that finished the book can be taken back (shown as a note with Undo). */
export type LogState = FormState & { undo?: ShelfUndo };

const comicSchema = z.object({
  metronId: z.string().regex(/^\d{1,12}$/),
  metronSeriesId: z.string().regex(/^\d{1,12}$/),
  seriesName: z.string().trim().min(1).max(300),
  number: z.string().trim().min(1).max(20),
  position: z.number().min(0).max(9999.99).nullable(),
  title: z.string().trim().min(1).max(500),
  coverUrl: httpsOrNull,
  publishedYear: z.number().int().min(1).max(3000).nullable(),
  kind: z.enum(COMIC_KINDS),
});

const manualSchema = z.object({
  title: z.string().trim().min(1, "Enter a title.").max(500),
  author: z.string().trim().max(200),
  pages: z.union([z.literal(""), z.coerce.number().int().min(1).max(50_000)]),
});

const placementSchema = z.object({
  // Where the book goes: your own shelf, or a club's reading list (admins only).
  status: z.enum(["reading", "want_to_read", "finished"]).default("reading"),
  // For a finished book: today, or before it was shelved (on a date, or "don't remember").
  finishedWhen: z.enum(["today", "earlier"]).default("earlier"),
  finishedOn: z.union([z.literal(""), z.iso.date()]).default(""),
  clubId: z.union([z.literal(""), z.uuid()]).default(""),
  clubStatus: z.enum(["current", "upcoming"]).default("current"),
  // Or a nomination in a club's book round.
  roundId: z.union([z.literal(""), z.uuid()]).default(""),
  pitch: z.string().trim().max(500).default(""),
});

/** A search result as one of your favorites (Top 8): in the catalog, never on your shelf. Whoever called saves the Top 8. */
export async function favoriteBookAction(input: BookCandidate): Promise<{ book: SpaceBook } | { error: string }> {
  const failed = { error: "Couldn't add that book. Try again." };
  const candidate = candidateSchema.safeParse(input);
  if (!candidate.success) return failed;
  if (!(await getViewer())) return { error: "Sign in again to add books." };
  const id = await upsertCandidate(await createClient(), candidate.data);
  if (!id) return failed;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select(BOOK_CARD_COLUMNS).eq("id", id).maybeSingle<SpaceBook>();
  return data ? { book: data } : failed;
}

/** Add a book from search results (or typed in by hand) to your shelf or a club's list. */
export async function addBookAction(_prev: FormState, formData: FormData): Promise<FormState> {
  let candidate: z.infer<typeof candidateSchema>;
  let comicBookId: string | null = null;
  const raw = formData.get("candidate");
  const rawComic = formData.get("comic");
  if (typeof rawComic === "string" && rawComic) {
    // An issue from Metron: saved with its details, then placed like any book.
    let json: unknown;
    try {
      json = JSON.parse(rawComic);
    } catch {
      return { error: "That comic didn't come through. Try again." };
    }
    const parsed = comicSchema.safeParse(json);
    if (!parsed.success) return { error: "That comic is missing details. Try another issue." };
    const supabase = await createClient();
    const { data: claims } = await supabase.auth.getClaims();
    const userId = claims?.claims?.sub;
    if (!userId) return { error: "Sign in again to add books." };
    // A trade's page then says how many of its issues were already read.
    const added = await addComicIssue(supabase, { ...parsed.data, storeDate: null, pageCount: null, authors: [], isbn13: null }, userId);
    if (!added) return { error: "Couldn't save that comic. Try again." };
    comicBookId = added.bookId;
    candidate = {
      title: parsed.data.title,
      subtitle: null,
      authors: [],
      coverUrl: parsed.data.coverUrl,
      publishedYear: parsed.data.publishedYear,
      pageCount: added.pageCount,
      isbn13: null,
      openLibraryId: null,
      googleBooksId: null,
    };
  } else if (typeof raw === "string" && raw) {
    let json: unknown;
    try {
      json = JSON.parse(raw);
    } catch {
      return { error: "That search result didn't come through. Try again." };
    }
    const parsed = candidateSchema.safeParse(json);
    if (!parsed.success) return { error: "That search result is missing details. Try another edition." };
    candidate = parsed.data;
  } else {
    const parsed = manualSchema.safeParse({
      title: formData.get("title") ?? "",
      author: formData.get("author") ?? "",
      pages: formData.get("pages") ?? "",
    });
    if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the book details." };
    candidate = {
      title: parsed.data.title,
      subtitle: null,
      authors: parsed.data.author ? [parsed.data.author] : [],
      coverUrl: null,
      publishedYear: null,
      pageCount: parsed.data.pages === "" ? null : parsed.data.pages,
      isbn13: null,
      openLibraryId: null,
      googleBooksId: null,
    };
  }

  const place = placementSchema.safeParse({
    status: formData.get("status") || undefined,
    finishedWhen: formData.get("finishedWhen") || undefined,
    finishedOn: formData.get("finishedOn") || undefined,
    clubId: formData.get("clubId") || undefined,
    clubStatus: formData.get("clubStatus") || undefined,
    roundId: formData.get("roundId") || undefined,
    pitch: formData.get("pitch") || undefined,
  });
  if (!place.success) return { error: "Invalid choice." };

  const bookId = comicBookId ?? (await upsertCandidate(await createClient(), candidate));
  if (!bookId) return { error: "Couldn't save that book. Try again." };

  const supabase = await createClient();

  if (place.data.roundId && place.data.clubId) {
    const { error } = await supabase
      .from("round_nominations")
      .insert({ round_id: place.data.roundId, book_id: bookId, pitch: place.data.pitch || null });
    if (error) {
      return {
        error:
          error.code === "23505"
            ? "That book is already nominated."
            : error.message.includes("all your nominations")
              ? "You've used all your nominations for this round."
              : "Nominations are closed for this round.",
      };
    }
    revalidatePath(`/clubs/${place.data.clubId}/vote`);
    revalidatePath(`/clubs/${place.data.clubId}`);
    redirect(`/clubs/${place.data.clubId}/vote`);
  }

  if (place.data.clubId) {
    const clubId = place.data.clubId;
    // Only one current read per club: moving a new book to current finishes the old one. Picking
    // the current book again leaves it be, or its "Reading since" would start over.
    if (place.data.clubStatus === "current") {
      await supabase
        .from("club_books")
        .update({ status: "finished" })
        .eq("club_id", clubId)
        .eq("status", "current")
        .neq("book_id", bookId);
    }
    const { error } = await supabase
      .from("club_books")
      .upsert({ club_id: clubId, book_id: bookId, status: place.data.clubStatus }, { onConflict: "club_id,book_id" });
    if (error) return { error: "Only club admins can set the club's books." };
    revalidatePath(`/clubs/${clubId}`);
    redirect(`/clubs/${clubId}`);
  }

  const finishedToday = place.data.status === "finished" && place.data.finishedWhen === "today";
  const { data: added, error } = await supabase
    .from("user_books")
    .upsert(
      {
        book_id: bookId,
        status: place.data.status,
        total_pages: candidate.pageCount,
        ...(finishedToday ? { progress_percent: 100, finished_on: new Date().toISOString().slice(0, 10) } : {}),
      },
      { onConflict: "user_id,book_id", ignoreDuplicates: true },
    )
    .select("id");
  if (error) return { error: "Couldn't add it to your library." };
  // Already in the library: move it to the chosen status (Read to Reading now is a re-read)
  // rather than doing nothing, and say so on the book page.
  let was: string | null = null;
  if (!added?.length) {
    const moved = await moveExisting(supabase, bookId, place.data.status, finishedToday ? new Date().toISOString().slice(0, 10) : place.data.finishedOn || null);
    if ("error" in moved) return { error: moved.error };
    was = moved.was;
  }
  // A graphic novel or manga volume found by title or ISBN: say so, where the catalog doesn't yet.
  const kind = z.enum(COMIC_KINDS).safeParse(formData.get("comicKind")).data;
  if (kind && !comicBookId) await supabase.rpc("set_book_comic_kind", { p_book: bookId, p_kind: kind });
  // Read before it was shelved: give it the real finish date (or none), not today.
  const newShelfId = added?.[0]?.id as string | undefined;
  if (newShelfId && place.data.status === "finished" && !finishedToday) {
    const { error: finishError } = await supabase.rpc("finish_book_earlier", {
      p_user_book: newShelfId,
      p_finished_on: place.data.finishedOn || null,
    });
    if (finishError) return { error: "Added, but couldn't set the finish date. Set it on the book page." };
  }
  revalidatePath("/shelf");
  revalidatePath("/home");
  // Only a book that's new to the library counts; moving one that was already there doesn't.
  if (newShelfId) {
    await trackUsage("Book.added", {
      "Book.status": place.data.status ?? "want_to_read",
      "Book.via": "search",
      "Book.kind": comicBookId || kind ? "comic" : "book",
    });
  }
  redirect(was ? `/books/${bookId}?was=${was}` : `/books/${bookId}`);
}

/**
 * Moves a book already in the reader's library to `status`, like dragging it there. Returns
 * the status it had, so the page can say what happened.
 */
async function moveExisting(
  supabase: Awaited<ReturnType<typeof createClient>>,
  bookId: string,
  status: "want_to_read" | "reading" | "finished" | "did_not_finish",
  finishedOn: string | null,
): Promise<{ was: string } | { error: string }> {
  const { data: claims } = await supabase.auth.getClaims();
  const userId = claims?.claims?.sub;
  if (!userId) return { error: "Sign in again to add books." };
  const { data: entry } = await supabase.from("user_books").select("id, status").eq("user_id", userId).eq("book_id", bookId).maybeSingle();
  if (!entry) return { error: "Couldn't add it to your library." };
  if (entry.status === status) return { was: entry.status };
  const { error } =
    status === "finished"
      ? await supabase.rpc("finish_book_earlier", { p_user_book: entry.id, p_finished_on: finishedOn })
      : await supabase
          .from("user_books")
          .update({ status, ...(status === "want_to_read" ? { finished_on: null } : {}) })
          .eq("id", entry.id);
  if (error) return { error: "Couldn't move it in your library." };
  return { was: entry.status };
}

/** Put a book you found (a club's, a friend's) on your own shelf: reading now, or want to read. */
export async function shelveBookAction(formData: FormData) {
  const bookId = z.uuid().parse(formData.get("bookId"));
  const status = z.enum(["reading", "want_to_read"]).default("reading").parse(formData.get("status") || undefined);
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count, comic_kind").eq("id", bookId).maybeSingle();
  const { data: added } = await supabase
    .from("user_books")
    .upsert({ book_id: bookId, status, total_pages: book?.page_count ?? null }, { onConflict: "user_id,book_id", ignoreDuplicates: true })
    .select("id");
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
  revalidatePath("/home");
  if (added?.length) {
    await trackUsage("Book.added", {
      "Book.status": status,
      // Which screen's button it was (a hidden field); anything else reads as the book page.
      "Book.via": fromList(BOOK_VIA, formData.get("via"), "book page"),
      "Book.kind": book?.comic_kind ? "comic" : "book",
    });
  }
  redirect(`/books/${bookId}`);
}

const alreadyReadSchema = z.object({
  bookId: z.uuid(),
  finishedOn: z.union([z.literal(""), z.iso.date()]).default(""),
  rating: z.union([z.literal(""), z.coerce.number().int().min(1).max(10)]).default(""),
});

/**
 * "Already read": shelve a book read before it was added, finished on a date or on one the
 * reader doesn't remember, with an optional rating. Like any past read, it adds no reading
 * time or streak days (no progress event is logged); a dated one counts toward that year.
 */
export async function shelveAsReadAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = alreadyReadSchema.safeParse({
    bookId: formData.get("bookId"),
    finishedOn: formData.get("finishedOn") || undefined,
    rating: formData.get("rating") || undefined,
  });
  if (!parsed.success) return { error: "Check the date and try again." };
  const { bookId, finishedOn, rating } = parsed.data;
  const supabase = await createClient();
  const { data: book } = await supabase.from("books").select("page_count, comic_kind").eq("id", bookId).maybeSingle();
  // Shelved as want-to-read first, so the finish goes through finish_book_earlier like every
  // other past read (which also stops the finished trigger from stamping today's date).
  const { data: added, error: shelveError } = await supabase
    .from("user_books")
    .upsert({ book_id: bookId, status: "want_to_read", total_pages: book?.page_count ?? null }, { onConflict: "user_id,book_id", ignoreDuplicates: true })
    .select("id");
  if (shelveError) return { error: "Couldn't add it to your library." };
  const { data: claims } = await supabase.auth.getClaims();
  const userId = claims?.claims?.sub;
  if (!userId) return { error: "Sign in again to add books." };
  const { data: shelf } = await supabase.from("user_books").select("id").eq("user_id", userId).eq("book_id", bookId).maybeSingle();
  if (!shelf) return { error: "Couldn't add it to your library." };
  const { error: finishError } = await supabase.rpc("finish_book_earlier", { p_user_book: shelf.id, p_finished_on: finishedOn || null });
  if (finishError) return { error: "Added, but couldn't mark it read. Try again from the book page." };
  if (rating !== "") {
    await supabase.from("user_books").update({ rating }).eq("id", shelf.id);
  }
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
  revalidatePath("/home");
  if (added?.length) {
    await trackUsage("Book.added", { "Book.status": "finished", "Book.via": "book page", "Book.kind": book?.comic_kind ? "comic" : "book" });
  }
  redirect(`/books/${bookId}`);
}

const logSchema = z.object({
  shelfId: z.uuid(),
  bookId: z.uuid(),
  format: z.enum(["physical", "ebook", "audiobook"]),
  mode: z.enum(["page", "percent", "time", "left", "chapter"]),
  position: z.string().max(40),
  chapterIndex: z.coerce.number().int().min(0).max(999).optional(),
  chapterTimeKind: z.enum(["in", "left"]).optional(),
  total: z.string().max(40).optional(),
  note: z.string().trim().max(1000).optional(),
  minutes: z.string().trim().max(20).optional(),
  stopTimer: z.literal("1").optional(),
  // How fast an Audible screenshot said it was playing.
  speed: z.coerce.number().min(0.5).max(3.5).optional().catch(undefined),
});

export async function logProgressAction(_prev: LogState, formData: FormData): Promise<LogState> {
  const parsed = logSchema.safeParse({
    shelfId: formData.get("shelfId"),
    bookId: formData.get("bookId"),
    format: formData.get("format"),
    mode: formData.get("mode"),
    position: formData.get("position") ?? "",
    total: formData.get("total") ?? undefined,
    chapterIndex: formData.get("chapterIndex") || undefined,
    chapterTimeKind: formData.get("chapterTimeKind") || undefined,
    note: formData.get("note") || undefined,
    minutes: formData.get("minutes") || undefined,
    stopTimer: formData.get("stopTimer") || undefined,
    speed: formData.get("speed") || undefined,
  });
  // Never filled in for the reader: it becomes how they read the book.
  if (!formData.get("format")) return { error: "Pick Paper, Ebook or Audiobook first." };
  if (!parsed.success) return { error: "Check what you entered." };
  const { shelfId, bookId, format, mode, position, total, note, chapterIndex, chapterTimeKind, stopTimer, speed } = parsed.data;
  // Time read: typed, or filled in by the reading timer. Empty is fine.
  const minutes = parsed.data.minutes ? parseMinutes(parsed.data.minutes) : null;
  if (parsed.data.minutes && minutes == null) return { error: "Enter the time read in minutes, like 25 or 1:05." };

  const { chapters, lists } = await getBookChapters(bookId);
  let entry: ProgressEntry;
  let chapterLabel: string | null = null;

  if (mode === "chapter") {
    const chapter = chapterIndex != null ? chapters[chapterIndex] : undefined;
    if (!chapter) return { error: "Pick a chapter." };
    chapterLabel = chapter.title;
    // Times inside a chapter are m:ss (or h:mm:ss), as players show them.
    const seconds = position.trim() ? chapterClock(position) : null;
    if (position.trim() && seconds == null) return { error: "Enter the time like 14:03, or leave it empty." };
    const fallbackLength = total?.trim() ? (chapterClock(total) ?? parseDuration(total) ?? undefined) : undefined;
    const percent =
      seconds == null
        ? chapter.startPercent
        : percentFromChapterTime(chapter, chapterTimeKind === "left" ? { left: seconds } : { elapsed: seconds }, fallbackLength);
    const positionSeconds =
      format === "audiobook" && chapter.audioStart != null && lists.audioSeconds
        ? Math.round(audioFromPercent(chapters, percent, lists.audioSeconds))
        : null;
    entry = { percent, page: null, positionSeconds, totalPages: null, totalSeconds: positionSeconds != null ? lists.audioSeconds : null };
  } else {
    const result = parseProgressEntry(mode as ProgressMode, position, total ?? null);
    if ("error" in result) return { error: result.error };
    entry = result;
    // Audiobook time: land at the same spot in the matching chapter rather than a straight ratio.
    if (entry.positionSeconds != null && entry.totalSeconds && sameAudioEdition(lists.audioSeconds, entry.totalSeconds)) {
      entry.percent = percentFromAudio(chapters, entry.positionSeconds, entry.totalSeconds);
    }
    chapterLabel = chapterAt(chapters, entry.percent)?.title ?? null;
  }

  const supabase = await createClient();
  // Remember the size of this reader's copy and the format they're using.
  const shelfUpdate: Record<string, unknown> = { format };
  if (entry.totalPages) shelfUpdate.total_pages = entry.totalPages;
  if (entry.totalSeconds) shelfUpdate.total_seconds = entry.totalSeconds;
  const { error: shelfError } = await supabase.from("user_books").update(shelfUpdate).eq("id", shelfId);
  if (shelfError) return { error: "Couldn't update your library." };
  // Logged to the end by a slip of the finger: Undo gives the place back.
  const undo = entry.percent >= 100 ? await shelfUndo(shelfId, bookId) : undefined;

  const { error } = await supabase.from("progress_events").insert({
    user_book_id: shelfId,
    format,
    percent: entry.percent,
    page: entry.page,
    position_seconds: entry.positionSeconds,
    chapter_label: chapterLabel,
    note: note ?? null,
    // Only sent with a time, so a log without one saves before the timer migration is deployed.
    ...(minutes != null ? { minutes } : {}),
    // Moved by the database to reading_measures, which only this reader can see.
    ...(speed != null && format === "audiobook" ? { measured: { speed, listening: true } } : {}),
  });
  if (error) return { error: "Couldn't save your progress. Try again." };
  // The timer has done its job once its time is in the log.
  if (stopTimer) await supabase.from("reading_timers").delete().eq("user_book_id", shelfId);

  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
  revalidatePath("/home");
  await trackUsage("Progress.logged", {
    "Progress.format": format,
    "Progress.mode": mode,
    // The website logs from the book page only (or the timer's Stop); the iPhone app also logs from Home and club pages.
    "Progress.via": stopTimer ? "timer" : "book page",
    "Progress.finished": entry.percent >= 100 ? "true" : "false",
  });
  if (stopTimer) revalidatePath("/", "layout");
  if (entry.percent >= 100) return { ok: "Finished! Nice work.", undo };
  return { ok: `Saved: ${percentText(entry.percent)}${chapterLabel ? `, ${chapterLabel}` : ""}.` };
}

/** "14:03" inside a chapter means minutes and seconds; "1:02:41" hours too. */
function chapterClock(text: string): number | null {
  const m = /^(\d{1,3}):(\d{2})(?::(\d{2}))?$/.exec(text.trim().replace(/^-/, ""));
  if (!m) return null;
  if (Number(m[2]) >= 60 || (m[3] != null && Number(m[3]) >= 60)) return null;
  return m[3] == null ? Number(m[1]) * 60 + Number(m[2]) : Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]);
}

const shelfSchema = z.object({
  shelfId: z.uuid(),
  bookId: z.uuid(),
  status: z.enum(["want_to_read", "reading", "finished", "did_not_finish"]).optional(),
  // Finishing: "today" logs it as reading done now; "earlier" is a book read before it was
  // shelved, finished on finishedOn (or no date), which counts no reading time.
  finishedWhen: z.enum(["today", "earlier"]).default("today"),
  finishedOn: z.union([z.literal(""), z.iso.date()]).default(""),
  spoilerShield: z.enum(["on", "off"]).optional(),
  private: z.enum(["on", "off"]).optional(),
});

/** How the book stands before a move, for Undo. Without an answer the move goes ahead, with no Undo. */
async function shelfUndo(shelfId: string, bookId: string): Promise<ShelfUndo | undefined> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("shelf_undo_point", { p_user_book: shelfId });
  return data && typeof data === "object" ? { shelfId, bookId, point: data as Record<string, unknown> } : undefined;
}

export async function updateShelfAction(formData: FormData): Promise<Saved<ShelfUndo>> {
  const parsed = shelfSchema.parse({
    shelfId: formData.get("shelfId"),
    bookId: formData.get("bookId"),
    status: formData.get("status") || undefined,
    finishedWhen: formData.get("finishedWhen") || undefined,
    finishedOn: formData.get("finishedOn") || undefined,
    spoilerShield: formData.get("spoilerShield") || undefined,
    private: formData.get("private") || undefined,
  });
  const { shelfId, bookId, status } = parsed;
  const supabase = await createClient();
  /** The change, and whether it reached the reader's copy (one that's gone changes nothing, with no error). */
  const change = async (values: Record<string, unknown>) => {
    const { data, error } = await supabase.from("user_books").update(values).eq("id", shelfId).select("id");
    return !error && data.length > 0;
  };

  const undo = status ? await shelfUndo(shelfId, bookId) : undefined;
  let saved = true;
  if (status === "finished" && parsed.finishedWhen === "earlier") {
    const { error } = await supabase.rpc("finish_book_earlier", { p_user_book: shelfId, p_finished_on: parsed.finishedOn || null });
    saved = !error;
  } else if (status === "finished") {
    // Log it, so the history and spoiler position agree with the status. An entry needs a format,
    // but the book keeps its own, or none: finishing it says nothing about how it was read.
    const { data: shelf } = await supabase.from("user_books").select("format").eq("id", shelfId).maybeSingle();
    const format = fromList(PROGRESS_FORMATS, shelf?.format, "physical");
    const { error } = await supabase.from("progress_events").insert({ user_book_id: shelfId, format, percent: 100 });
    saved = !error;
    if (saved) {
      await trackUsage("Progress.logged", { "Progress.format": format, "Progress.mode": "finished", "Progress.via": "book page", "Progress.finished": "true" });
    }
  } else if (status) {
    saved = await change({ status, ...(status === "want_to_read" ? { finished_on: null } : {}) });
  }
  if (parsed.spoilerShield) saved = (await change({ spoiler_shield: parsed.spoilerShield === "on" })) && saved;
  if (parsed.private) {
    saved = (await change({ private: parsed.private === "on" })) && saved;
    revalidatePath("/stats");
  }
  shelfChanged(bookId);
  if (!saved) return { error: DIDNT_SAVE };
  if (!status) return {};
  return { note: status === "finished" && undo?.point.status === "finished" ? "Finish date saved" : movedNotice(status), undo };
}

/** Undo after a move or a finish: the book goes back to how it stood, wherever it was moved from. */
export async function undoShelfMoveAction(undo: ShelfUndo): Promise<Saved> {
  const parsed = z.object({ shelfId: z.uuid(), bookId: z.uuid(), point: z.record(z.string(), z.unknown()) }).parse(undo);
  const supabase = await createClient();
  const { error } = await supabase.rpc("undo_shelf_move", { p_user_book: parsed.shelfId, p_point: parsed.point });
  if (error) return { error: "That couldn't be undone. Try again from the book's page." };
  shelfChanged(parsed.bookId);
  // The page you're on by now shows it too.
  refresh();
  return {};
}

function shelfChanged(bookId: string) {
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
  revalidatePath("/home");
}

/**
 * The Edit details page: your copy's series and genre, and what kind of comic the book is.
 * Only what changed is written; then it's back to where the page was opened.
 */
export async function saveBookDetailsAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const bookId = z.uuid().parse(formData.get("bookId"));
  const viewer = await getViewer();
  if (!viewer) return { error: "Sign in again to save this." };
  const supabase = await createClient();
  const { data: copy } = await supabase
    .from("user_books")
    .select(
      "id, status, updated_at, format, own_genre, series_name:own_series_name, series_position:own_series_position, book:books!inner(title, subtitle, series_name, series_position, series_count, comic_kind)",
    )
    .eq("user_id", viewer.id)
    .eq("book_id", bookId)
    .maybeSingle<SeriesSource & { id: string; format: ReadingFormat | null; own_genre: string | null; book: { comic_kind: string | null } }>();
  if (!copy) return { error: "This book isn't in your library anymore." };

  const update: { format?: ReadingFormat | null; own_genre?: string | null; own_series_name?: string | null; own_series_position?: number | null } = {};
  const series = seriesEdit(copy, {
    name: String(formData.get("seriesName") ?? ""),
    position: String(formData.get("seriesPosition") ?? ""),
  });
  if (series && "error" in series) return { error: series.error };
  if (series) {
    update.own_series_name = series.series_name;
    update.own_series_position = series.series_position;
  }
  const picked = String(formData.get("genre") ?? "");
  if (picked !== "" && !genre(picked)) return { error: "Pick a genre from the list." };
  if (picked !== (copy.own_genre ?? "")) update.own_genre = picked || null;
  const format = FORMATS.find((f) => f === formData.get("format")) ?? null;
  if (format !== copy.format) update.format = format;

  const kind = z.enum(COMIC_KINDS).safeParse(formData.get("kind"));
  if (kind.success && kind.data !== copy.book.comic_kind) {
    const { error } = await supabase.rpc("set_book_comic_kind", { p_book: bookId, p_kind: kind.data });
    if (error) return { error: "Someone already set what kind of comic this is." };
  }
  if (Object.keys(update).length > 0) {
    const { error } = await supabase.from("user_books").update(update).eq("id", copy.id);
    if (error) return { error: "That didn't save. Try again." };
  }
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
  redirect(safeNextPath(formData.get("back")?.toString(), `/books/${bookId}`));
}

export async function removeFromShelfAction(formData: FormData): Promise<Saved> {
  const shelfId = z.uuid().parse(formData.get("shelfId"));
  const supabase = await createClient();
  const { error } = await supabase.from("user_books").delete().eq("id", shelfId);
  if (error) return { error: DIDNT_REMOVE };
  revalidatePath("/shelf");
  revalidatePath("/home");
  redirect("/shelf");
}

/** Undo a mistaken entry. The shelf falls back to the latest remaining event. */
export async function deleteProgressEventAction(formData: FormData): Promise<{ error?: string }> {
  const eventId = z.coerce.number().int().positive().parse(formData.get("eventId"));
  const bookId = z.uuid().parse(formData.get("bookId"));
  const supabase = await createClient();
  const { error } = await supabase.from("progress_events").delete().eq("id", eventId);
  if (error) return { error: "That didn't delete. Try again." };
  revalidatePath(`/books/${bookId}`);
  revalidatePath("/shelf");
  // The reading history lists the entry too, and is where it may have been deleted from.
  revalidatePath("/stats/history");
  return {};
}

const reviewSchema = z.object({
  shelfId: z.uuid(),
  bookId: z.uuid(),
  rating: z.union([z.literal(""), z.coerce.number().int().min(1).max(10)]),
  review: z.string().trim().max(5000, "Keep reviews under 5,000 characters."),
  spoilers: z.boolean(),
  moods: z.array(z.enum(MOODS)).max(MAX_MOODS, `Pick up to ${MAX_MOODS} moods.`),
  pace: z.union([z.literal(""), z.enum(PACES)]),
});

/** Save (or clear) the reader's rating, review, moods and pace for a shelf entry. */
export async function saveReviewAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = reviewSchema.safeParse({
    shelfId: formData.get("shelfId"),
    bookId: formData.get("bookId"),
    rating: formData.get("rating") ?? "",
    review: formData.get("review") ?? "",
    spoilers: formData.get("spoilers") === "on",
    moods: formData.getAll("moods"),
    pace: formData.get("pace") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check your review and try again." };
  const r = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase
    .from("user_books")
    .update({
      rating: r.rating === "" ? null : r.rating,
      review: r.review || null,
      review_has_spoilers: r.review ? r.spoilers : false,
      moods: r.moods,
      pace: r.pace || null,
    })
    .eq("id", r.shelfId);
  if (error) return { error: "Couldn't save your review. Try again." };
  revalidatePath(`/books/${r.bookId}`);
  revalidatePath("/shelf");
  return { ok: "Saved." };
}

/** One tap on the book page's stars: saves just the rating (1–10), leaving moods, pace and review alone. */
export async function rateBookAction(shelfId: string, bookId: string, rating: number | null): Promise<FormState> {
  const parsed = z
    .object({ shelfId: z.uuid(), bookId: z.uuid(), rating: z.number().int().min(1).max(10).nullable() })
    .safeParse({ shelfId, bookId, rating });
  if (!parsed.success) return { error: "Couldn't save your rating. Try again." };
  const supabase = await createClient();
  const { error } = await supabase.from("user_books").update({ rating: parsed.data.rating }).eq("id", parsed.data.shelfId);
  if (error) return { error: "Couldn't save your rating. Try again." };
  revalidatePath(`/books/${parsed.data.bookId}`);
  revalidatePath("/shelf");
  return { ok: "Saved." };
}

/** Clear the reader's rating, review, moods and pace, leaving the book on their shelf. */
export async function clearReviewAction(formData: FormData): Promise<FormState> {
  const ids = z.object({ shelfId: z.uuid(), bookId: z.uuid() }).safeParse({
    shelfId: formData.get("shelfId"),
    bookId: formData.get("bookId"),
  });
  if (!ids.success) return { error: "Couldn't remove your review. Try again." };
  const supabase = await createClient();
  const { error } = await supabase
    .from("user_books")
    .update({ rating: null, review: null, review_has_spoilers: false, moods: [], pace: null })
    .eq("id", ids.data.shelfId);
  if (error) return { error: "Couldn't remove your review. Try again." };
  revalidatePath(`/books/${ids.data.bookId}`);
  revalidatePath("/shelf");
  return { ok: "Removed." };
}

const catchUpSchema = z.object({
  bookId: z.uuid(),
  through: z.coerce.number().min(0).max(9999.99),
  finishedWhen: z.enum(["earlier", "date"]).default("earlier"),
  finishedOn: z.union([z.literal(""), z.iso.date()]).default(""),
});

/**
 * Catching up on a series: from an issue's page, mark every issue of its series up to the
 * chosen number read (they're added to the library as past reads).
 */
export async function catchUpSeriesAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = catchUpSchema.safeParse({
    bookId: formData.get("bookId"),
    through: formData.get("through"),
    finishedWhen: formData.get("finishedWhen") || undefined,
    finishedOn: formData.get("finishedOn") || undefined,
  });
  if (!parsed.success) return { error: "Pick an issue number." };
  const supabase = await createClient();
  const { data: book } = await supabase
    .from("books")
    .select("metron_series_id, series_name, comic_kind")
    .eq("id", parsed.data.bookId)
    .maybeSingle();
  if (!book?.metron_series_id || !book.series_name) return { error: "This comic isn't linked to a series." };
  if (!(await withinRateLimit(supabase, "comics"))) return { error: RATE_LIMITED_MESSAGE };
  try {
    const { marked } = await catchUpSeries(
      supabase,
      { metronSeriesId: book.metron_series_id, name: book.series_name, kind: book.comic_kind ?? "issue" },
      parsed.data.through,
      parsed.data.finishedWhen === "date" && parsed.data.finishedOn ? parsed.data.finishedOn : null,
    );
    revalidatePath(`/books/${parsed.data.bookId}`);
    revalidatePath("/shelf");
    revalidatePath("/home");
    // One signal for the catch-up, however many issues it marked.
    if (marked > 0) await trackUsage("Book.added", { "Book.status": "finished", "Book.via": "series", "Book.kind": "comic" });
    return { ok: marked === 0 ? "You'd already read all of those." : `Marked ${marked} ${marked === 1 ? "issue" : "issues"} read.` };
  } catch (error) {
    return { error: error instanceof MetronError ? error.message : "Couldn't mark those issues read. Try again." };
  }
}

const addSeriesSchema = z.object({
  metronSeriesId: z.string().regex(/^\d{1,12}$/),
  seriesName: z.string().trim().min(1).max(300),
  kind: z.enum(COMIC_KINDS).default("issue"),
  status: z.enum(SERIES_ADD_STATUSES),
  finishedOn: z.union([z.literal(""), z.iso.date()]).default(""),
});

/**
 * Add a whole series from comic search in one step: every issue as read (a run they've
 * finished) or on Want to read. Issues already in the library stay as they are.
 */
export async function addComicSeriesAction(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = addSeriesSchema.safeParse({
    metronSeriesId: formData.get("metronSeriesId"),
    seriesName: formData.get("seriesName"),
    kind: formData.get("kind") || undefined,
    status: formData.get("status"),
    finishedOn: (formData.get("finishedWhen") === "date" && formData.get("finishedOn")) || undefined,
  });
  if (!parsed.success) return { error: "That series didn't come through. Try again." };
  const { metronSeriesId, seriesName, kind, status, finishedOn } = parsed.data;
  const supabase = await createClient();
  if (!(await withinRateLimit(supabase, "comics"))) return { error: RATE_LIMITED_MESSAGE };
  try {
    const { added } = await addSeries(
      supabase,
      { metronSeriesId, name: seriesName, kind },
      { through: null, status, finishedOn: status === "finished" && finishedOn ? finishedOn : null },
    );
    revalidatePath("/shelf");
    revalidatePath("/home");
    // One signal for the series, however many issues it added.
    if (added > 0) await trackUsage("Book.added", { "Book.status": status, "Book.via": "series", "Book.kind": "comic" });
    return { ok: seriesAddedMessage(added, status, kind) };
  } catch (error) {
    return { error: error instanceof MetronError ? error.message : "Couldn't add that series. Try again." };
  }
}

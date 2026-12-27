"use client";

import Link from "next/link";
import { useActionState, useState } from "react";
import {
  deleteQuoteAction,
  pinQuoteAction,
  postQuoteToClubAction,
  saveQuoteAction,
  type PinState,
  type PostQuoteState,
  type QuoteFormState,
} from "@/app/(app)/books/quote-actions";
import { ReportForm } from "@/components/report-button";
import { SharePicturePanel } from "@/components/share-picture";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import { MoreMenu, MoreMenuDivider, MoreMenuItem, MoreMenuSubmit } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { menuItem } from "@/components/ui/menu";
import { chapterAt, type Chapter } from "@/domain/chapters";
import { displayText } from "@/domain/moderation";
import { quoteCardFileName, quoteCardProblem } from "@/domain/quote-card";
import { POST_OFFLINE } from "@/domain/discussion";
import { NOTE_MAX, QUOTE_MAX, cleanQuote, placeText, quoteShareText, type Quote, type QuoteClub } from "@/domain/quotes";
import { cn } from "@/lib/cn";
import { reachPercent } from "@/domain/progress";
import { formatCount } from "@/domain/words";

/** What the form needs to know about the book to place a quote in it. */
export interface QuoteBook {
  id: string;
  title: string;
  authors: string[];
  chapters: Chapter[];
  /** Pages in the reader's own copy, else the catalog's count. */
  totalPages: number | null;
  /** Where the reader is now, for a new quote's starting place. */
  startPercent: number | null;
  /** For the share card. */
  coverUrl?: string | null;
  /** The reader's clubs that have this book: their own quotes can be posted to those discussions. */
  clubs?: QuoteClub[];
}

type Editable = Pick<Quote, "id" | "body" | "note" | "percent" | "place_label" | "visibility">;

const trim1 = (n: number) => String(Math.round(n * 10) / 10);

/**
 * Add or edit a quote: the passage, where it is in the book, a note, and Only me. The place
 * starts at the reader's own progress; changing the chapter, the page or the percent keeps
 * the other two in step.
 */
export function QuoteForm({ book, quote, onDone }: { book: QuoteBook; quote?: Editable; onDone: () => void }) {
  const startPercent = quote ? quote.percent : book.startPercent;
  const labelPage = quote?.place_label?.match(/^p\. (\d+)$/)?.[1] ?? null;
  const labelChapter = quote?.place_label ? book.chapters.find((c) => c.title === quote.place_label) : undefined;
  const pageOf = (pct: number) => (book.totalPages ? String(Math.max(1, Math.round((pct / 100) * book.totalPages))) : "");

  const [body, setBody] = useState(quote?.body ?? "");
  const [percent, setPercent] = useState(startPercent == null ? "" : trim1(startPercent));
  const [page, setPage] = useState(labelPage ?? (startPercent == null ? "" : pageOf(startPercent)));
  // Only a page the reader typed is sent (and shown as "p. 214"); one worked out from the percent isn't.
  const [typedPage, setTypedPage] = useState(labelPage != null);
  const [chapter, setChapter] = useState<number | "">(
    labelChapter?.index ?? (startPercent != null && !labelPage ? (chapterAt(book.chapters, startPercent)?.index ?? "") : ""),
  );
  const [onlyMe, setOnlyMe] = useState(quote?.visibility === "private");
  const [state, action, pending] = useActionState<QuoteFormState, FormData>(async (prev, data) => {
    const result = await saveQuoteAction(prev, data);
    if (result.saved) onDone();
    return result;
  }, {});

  const length = cleanQuote(body).length;
  const over = length > QUOTE_MAX;

  function changePercent(value: string) {
    setPercent(value);
    setTypedPage(false);
    const n = Number(value);
    if (value === "" || !Number.isFinite(n)) return;
    setPage(pageOf(n));
    if (book.chapters.length > 0) setChapter(chapterAt(book.chapters, n)?.index ?? "");
  }

  function changePage(value: string) {
    setPage(value);
    setTypedPage(value !== "");
    const n = Number(value);
    if (value === "" || !Number.isFinite(n) || !book.totalPages) return;
    const pct = Math.min(100, (n / book.totalPages) * 100);
    setPercent(trim1(pct));
    if (book.chapters.length > 0) setChapter(chapterAt(book.chapters, pct)?.index ?? "");
  }

  function changeChapter(value: string) {
    if (value === "") return setChapter("");
    const picked = book.chapters[Number(value)];
    setChapter(picked.index);
    const n = Number(percent);
    // Already inside that chapter: keep the exact place. Otherwise go to the chapter's end,
    // so nobody still reading the chapter is shown the quote early.
    if (percent !== "" && n >= picked.startPercent && n <= picked.endPercent) return;
    const end = reachPercent(picked.endPercent);
    setPercent(String(end));
    setPage(pageOf(end));
    setTypedPage(false);
  }

  const control = "h-10 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink";
  return (
    <form action={action} className="flex flex-col gap-3">
      <input type="hidden" name="quoteId" value={quote?.id ?? ""} />
      <input type="hidden" name="bookId" value={book.id} />
      <div className="flex flex-col gap-1">
        <Textarea
          name="body"
          required
          value={body}
          onChange={(e) => setBody(e.target.value)}
          placeholder="Type or paste the passage"
          aria-label="The passage"
          aria-invalid={over || undefined}
          autoFocus
          className="min-h-28 font-display text-base"
        />
        <p className={cn("self-end text-xs tabular-nums", over ? "text-danger" : "text-ink-faint")}>
          {formatCount(length)} / {formatCount(QUOTE_MAX)}
        </p>
      </div>

      <fieldset className="flex flex-col gap-1.5">
        <legend className="mb-1.5 text-sm font-medium text-ink">Where in the book</legend>
        <div className="flex flex-wrap items-center gap-2">
          {book.chapters.length > 0 && (
            <select
              name="chapter"
              aria-label="Chapter"
              value={chapter}
              onChange={(e) => changeChapter(e.target.value)}
              className={cn(control, "max-w-full min-w-0 flex-1 basis-48")}
            >
              <option value="">No chapter</option>
              {book.chapters.map((c) => (
                <option key={c.index} value={c.index}>
                  {c.title}
                </option>
              ))}
            </select>
          )}
          {book.totalPages != null && (
            <label className="flex items-center gap-1.5 text-sm text-ink-muted">
              Page
              <input
                name={typedPage ? "page" : undefined}
                type="number"
                inputMode="numeric"
                min={1}
                max={book.totalPages}
                value={page}
                onChange={(e) => changePage(e.target.value)}
                className={cn(control, "w-20")}
              />
            </label>
          )}
          <label className="flex items-center gap-1.5 text-sm text-ink-muted">
            <input
              name={typedPage ? undefined : "percent"}
              type="number"
              inputMode="decimal"
              min={0}
              max={100}
              step="any"
              value={percent}
              onChange={(e) => changePercent(e.target.value)}
              aria-label="Percent of the way through"
              className={cn(control, "w-20")}
            />
            %
          </label>
        </div>
        <p className="text-xs text-ink-faint">Friends who haven&apos;t read that far won&apos;t be shown it.</p>
      </fieldset>

      <Input name="note" defaultValue={quote?.note ?? ""} maxLength={NOTE_MAX} placeholder="Add a note (optional)" aria-label="Your note" />

      <label className="flex items-center gap-2 text-sm text-ink">
        <input type="checkbox" name="onlyMe" checked={onlyMe} onChange={(e) => setOnlyMe(e.target.checked)} className="size-5 shrink-0 accent-accent" />
        Only me
        <span className="text-xs text-ink-faint">{onlyMe ? "Nobody else sees this quote." : "People who can see your library see it."}</span>
      </label>

      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex gap-2">
        <Button type="submit" size="sm" disabled={pending || over}>
          {pending ? "Saving…" : quote ? "Save changes" : "Save quote"}
        </Button>
        <Button size="sm" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

/** "Add a quote", folded behind its button. */
export function AddQuote({ book, label = "Add a quote" }: { book: QuoteBook; label?: string }) {
  const [open, setOpen] = useState(false);
  if (!open) {
    return (
      <div>
        <Button size="sm" variant="secondary" aria-expanded={false} onClick={() => setOpen(true)}>
          {label}
        </Button>
      </div>
    );
  }
  return (
    <div className="rounded-xl border border-line p-3">
      <QuoteForm book={book} onDone={() => setOpen(false)} />
    </div>
  );
}

/** Share a quote as text (the phone's share sheet) or copy it, with a link to its book. */
function ShareQuoteButton({ quote, source }: { quote: Pick<Quote, "body" | "book_id">; source: QuoteSource }) {
  const [copied, setCopied] = useState(false);
  async function share() {
    const text = quoteShareText(quote.body, source.title, source.authors, new URL(`/books/${quote.book_id}`, window.location.origin).toString());
    if (navigator.share) {
      try {
        await navigator.share({ text });
        return;
      } catch {
        // Cancelled, or not allowed here: fall back to copying.
      }
    }
    await navigator.clipboard?.writeText(text);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  }
  return (
    <Button size="sm" variant="ghost" onClick={share}>
      {copied ? "Copied" : "Share"}
    </Button>
  );
}

/** What the share card needs to know about the book. */
export interface QuoteSource {
  title: string;
  authors: string[];
  coverUrl?: string | null;
}

/** Under the picture. The same words on iPhone (QuoteCard.linkNote). */
const QUOTE_LINK_NOTE = "Share sends a Book Worms link with the picture, so friends can join.";

/** The quote as a picture to share (POST /api/v1/quote-card), square or tall, Night or Paper. */
function ShareCardPanel({ quote: { body, book_id }, source, onDone }: { quote: Pick<Quote, "body" | "book_id">; source: QuoteSource; onDone: () => void }) {
  return (
    <SharePicturePanel
      request={{
        endpoint: "/api/v1/quote-card",
        payload: { body, title: source.title, author: source.authors[0] ?? null, coverUrl: source.coverUrl ?? null },
        fileName: quoteCardFileName(source.title),
        alt: `“${body}” on a card to share`,
        problem: (shape) => quoteCardProblem(body, shape),
        linkPath: `/books/${book_id}`,
        linkNote: QUOTE_LINK_NOTE,
      }}
      onDone={onDone}
    />
  );
}

/**
 * Post your quote to a club's discussion of the book. It lands at the quote's place, so
 * members who haven't read that far aren't shown it.
 */
function PostToClubPanel({ quote, clubs, onDone }: { quote: Pick<Quote, "id" | "percent" | "place_label">; clubs: QuoteClub[]; onDone: () => void }) {
  const [state, action, pending] = useActionState<PostQuoteState, FormData>(
    (prev, data) => postQuoteToClubAction(prev, data).catch(() => ({ error: POST_OFFLINE })),
    {},
  );
  const posted = state.posted && clubs.find((c) => c.clubBookId === state.posted?.clubBookId);
  const place = placeText(quote.percent, quote.place_label);
  return (
    <div className="flex flex-col gap-3 rounded-xl border border-line p-3">
      {posted ? (
        <p className="text-sm text-ink" role="status">
          Posted to {posted.name}.{" "}
          <Link href={`/clubs/${posted.clubId}/books/${posted.clubBookId}`} className="font-semibold text-accent hover:underline">
            Open the discussion
          </Link>
        </p>
      ) : (
        <p className="text-sm text-ink-muted">
          It goes in the club&apos;s discussion{place ? ` at ${place}` : ""}, with your note. Members who haven&apos;t read that far won&apos;t see it.
        </p>
      )}
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex flex-wrap gap-2">
        {!posted &&
          clubs.map((club) => (
            <form key={club.clubBookId} action={action} className="contents">
              <input type="hidden" name="quoteId" value={quote.id} />
              <input type="hidden" name="clubBookId" value={club.clubBookId} />
              <Button type="submit" size="sm" disabled={pending}>
                Post to {club.name}
              </Button>
            </form>
          ))}
        <Button size="sm" variant="ghost" onClick={onDone}>
          {posted ? "Done" : "Cancel"}
        </Button>
      </div>
    </div>
  );
}

/** "Delete this quote?", opened from the three-dot menu: one more tap to confirm, or Keep. */
function DeleteConfirm({ quote, onKeep }: { quote: Pick<Quote, "id" | "book_id">; onKeep: () => void }) {
  return (
    <form action={deleteQuoteAction} className="flex flex-wrap items-center gap-1 pl-1">
      <input type="hidden" name="quoteId" value={quote.id} />
      <input type="hidden" name="bookId" value={quote.book_id} />
      <span className="px-1 text-sm text-ink-muted">Delete this quote?</span>
      <Button type="submit" size="sm" variant="danger">
        Delete
      </Button>
      <Button size="sm" variant="ghost" onClick={onKeep}>
        Keep
      </Button>
    </form>
  );
}

export interface QuoteItemProps {
  quote: Quote;
  /** Who saved it (a book page) or which book it's from (a profile): shown under the passage. */
  byline?: { name: string; href: string; avatar?: { name: string; src: string | null } };
  /** For the share text and the share card. */
  source: QuoteSource;
  /** What a covered quote says instead of its text. */
  coveredText: string;
  filterProfanity: boolean;
  /** With the book's details, your own quote can be edited in place. */
  book?: QuoteBook;
  /** Without them (a profile), "Edit" goes to the book's page. */
  editHref?: string;
  /** Extra classes for the list item (a card on profiles). */
  className?: string;
}

/**
 * One quote: the passage, the reader's note, where it's from, and what you can do with it.
 * A quote from a book the person looking hasn't started stays covered until they tap it.
 */
export function QuoteItem({ quote, byline, source, coveredText, filterProfanity, book, editHref, className }: QuoteItemProps) {
  const [revealed, setRevealed] = useState(false);
  const [editing, setEditing] = useState(false);
  const [sharingCard, setSharingCard] = useState(false);
  const [posting, setPosting] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [pin, pinAction] = useActionState<PinState, FormData>(pinQuoteAction, {});
  const clubs = quote.mine && quote.percent != null ? (book?.clubs ?? []) : [];
  const place = placeText(quote.percent, quote.place_label);

  const who = byline && (
    <Link href={byline.href} className="inline-flex items-center gap-1.5 font-medium text-ink-muted hover:text-ink">
      {byline.avatar && <Avatar name={byline.avatar.name} src={byline.avatar.src} size="sm" className="size-5 text-[9px]" />}
      {byline.name}
    </Link>
  );

  if (quote.covered && !revealed) {
    return (
      <li className={cn("flex flex-col items-start gap-2 rounded-xl border border-dashed border-line p-3", className && "justify-center")}>
        <p className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-ink-muted">
          {who}
          <span>{coveredText}</span>
        </p>
        <Button size="sm" variant="secondary" onClick={() => setRevealed(true)}>
          Tap to reveal
        </Button>
      </li>
    );
  }

  if (editing && book) {
    return (
      <li className="rounded-xl border border-line p-3">
        <QuoteForm book={book} quote={quote} onDone={() => setEditing(false)} />
      </li>
    );
  }

  const body = quote.mine ? quote.body : displayText(quote.body, filterProfanity);
  const note = quote.note && (quote.mine ? quote.note : displayText(quote.note, filterProfanity));
  return (
    <li data-own-menu onContextMenu={openOwnMenu} className={className}>
      <figure className="flex flex-col gap-2">
        <blockquote className="border-l-2 border-accent pl-3 font-display text-[17px] leading-relaxed whitespace-pre-line text-ink">“{body}”</blockquote>
        {note && <p className="pl-3.5 text-sm text-ink-muted">{note}</p>}
        <figcaption className="flex flex-wrap items-center gap-x-2 gap-y-1 pl-3.5 text-xs text-ink-faint">
          {who}
          {place && <span>{place}</span>}
          {quote.pinned && <Badge tone="accent">Pinned</Badge>}
          {quote.visibility === "private" && <Badge>Only me</Badge>}
        </figcaption>
        {/* Share stays a button; the rest waits in a three-dot menu, as in the iPhone app. */}
        <div className="flex items-center gap-1 pl-1">
          <ShareQuoteButton quote={quote} source={source} />
          <MoreMenu label="More for this quote" align="left">
            <MoreMenuItem onSelect={() => setSharingCard(true)}>Share as picture</MoreMenuItem>
            {clubs.length > 0 && <MoreMenuItem onSelect={() => setPosting(true)}>Post to club</MoreMenuItem>}
            {quote.mine && book && <MoreMenuItem onSelect={() => setEditing(true)}>Edit</MoreMenuItem>}
            {quote.mine && !book && editHref && (
              <Link href={editHref} role="menuitem" className={menuItem}>
                Edit
              </Link>
            )}
            {quote.mine && quote.visibility === "shelf" && (
              <form action={pinAction}>
                <input type="hidden" name="quoteId" value={quote.id} />
                <input type="hidden" name="bookId" value={quote.book_id} />
                <input type="hidden" name="pin" value={quote.pinned ? "off" : "on"} />
                <MoreMenuSubmit>{quote.pinned ? "Unpin from profile" : "Pin to profile"}</MoreMenuSubmit>
              </form>
            )}
            <MoreMenuDivider />
            {quote.mine ? (
              <MoreMenuItem danger onSelect={() => setDeleting(true)}>
                Delete
              </MoreMenuItem>
            ) : (
              <MoreMenuItem danger onSelect={() => setReporting(true)}>
                Report
              </MoreMenuItem>
            )}
          </MoreMenu>
        </div>
        {pin.error && (
          <p role="alert" className="pl-3.5 text-xs text-danger">
            {pin.error}
          </p>
        )}
        {deleting && <DeleteConfirm quote={quote} onKeep={() => setDeleting(false)} />}
        {reporting && <ReportForm subjectType="quote" subjectId={quote.id} onCancel={() => setReporting(false)} />}
        {sharingCard && <ShareCardPanel quote={quote} source={source} onDone={() => setSharingCard(false)} />}
        {posting && clubs.length > 0 && <PostToClubPanel quote={quote} clubs={clubs} onDone={() => setPosting(false)} />}
      </figure>
    </li>
  );
}

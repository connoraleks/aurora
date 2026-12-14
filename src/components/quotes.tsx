"use client";

import Link from "next/link";
import { useActionState, useEffect, useState } from "react";
import {
  deleteQuoteAction,
  pinQuoteAction,
  postQuoteToClubAction,
  saveQuoteAction,
  type PinState,
  type PostQuoteState,
  type QuoteFormState,
} from "@/app/(app)/books/quote-actions";
import { ReportButton } from "@/components/report-button";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import { chapterAt, type Chapter } from "@/domain/chapters";
import { displayText } from "@/domain/moderation";
import { quoteCardFileName, quoteCardProblem, type QuoteCardShape, type QuoteCardTheme } from "@/domain/quote-card";
import { NOTE_MAX, QUOTE_MAX, cleanQuote, placeText, quoteShareText, type Quote, type QuoteClub } from "@/domain/quotes";
import { cn } from "@/lib/cn";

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
    const end = Math.min(100, Math.ceil(picked.endPercent));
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
          {length.toLocaleString("en")} / {QUOTE_MAX.toLocaleString("en")}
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
        <input type="checkbox" name="onlyMe" checked={onlyMe} onChange={(e) => setOnlyMe(e.target.checked)} className="size-4 accent-accent" />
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

/** Share a quote as text (the phone's share sheet) or copy it. */
function ShareQuoteButton({ text }: { text: string }) {
  const [copied, setCopied] = useState(false);
  async function share() {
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

const SHAPES: { value: QuoteCardShape; label: string }[] = [
  { value: "square", label: "Square" },
  { value: "tall", label: "Tall (stories)" },
];
const THEMES: { value: QuoteCardTheme; label: string }[] = [
  { value: "night", label: "Night" },
  { value: "paper", label: "Paper" },
];

/**
 * The quote as a picture to share: square or tall, Night or Paper. The website draws it
 * (POST /api/v1/quote-card); this shows it and hands it to the share sheet or saves it.
 */
function ShareCardPanel({ body, source, onDone }: { body: string; source: QuoteSource; onDone: () => void }) {
  const [shape, setShape] = useState<QuoteCardShape>("square");
  const [theme, setTheme] = useState<QuoteCardTheme>("night");
  const [card, setCard] = useState<{ key: string; url: string; file: File } | null>(null);
  const [failed, setFailed] = useState<{ key: string; message: string } | null>(null);
  const key = `${shape}:${theme}`;
  const tooLong = quoteCardProblem(body, shape);

  useEffect(() => {
    if (tooLong) return;
    const stop = new AbortController();
    let made: string | null = null;
    (async () => {
      try {
        const res = await fetch("/api/v1/quote-card", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ body, title: source.title, author: source.authors[0] ?? null, coverUrl: source.coverUrl ?? null, shape, theme }),
          signal: stop.signal,
        });
        if (!res.ok) {
          const problem = (await res.json().catch(() => null)) as { message?: string } | null;
          setFailed({ key, message: problem?.message ?? "The card couldn't be drawn. Try again." });
          return;
        }
        const blob = await res.blob();
        made = URL.createObjectURL(blob);
        setCard({ key, url: made, file: new File([blob], quoteCardFileName(source.title), { type: "image/png" }) });
      } catch {
        if (!stop.signal.aborted) setFailed({ key, message: "The card couldn't be drawn. Check your connection and try again." });
      }
    })();
    return () => {
      stop.abort();
      if (made) URL.revokeObjectURL(made);
    };
  }, [body, source.title, source.authors, source.coverUrl, shape, theme, key, tooLong]);

  const ready = card?.key === key ? card : null;
  const error = tooLong ?? (failed?.key === key ? failed.message : null);
  const canShareFile = ready != null && typeof navigator !== "undefined" && !!navigator.canShare?.({ files: [ready.file] });

  async function share() {
    if (!ready) return;
    try {
      await navigator.share({ files: [ready.file] });
    } catch {
      // Cancelled: nothing to do.
    }
  }

  const chip = (on: boolean) =>
    cn("h-8 rounded-full border px-3 text-sm font-medium", on ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:text-ink");
  return (
    <div className="flex flex-col gap-3 rounded-xl border border-line p-3">
      <div className="flex flex-wrap gap-2" role="group" aria-label="Card shape and look">
        {SHAPES.map((s) => (
          <button key={s.value} type="button" aria-pressed={shape === s.value} onClick={() => setShape(s.value)} className={chip(shape === s.value)}>
            {s.label}
          </button>
        ))}
        <span className="w-px self-stretch bg-line" aria-hidden />
        {THEMES.map((t) => (
          <button key={t.value} type="button" aria-pressed={theme === t.value} onClick={() => setTheme(t.value)} className={chip(theme === t.value)}>
            {t.label}
          </button>
        ))}
      </div>
      {error ? (
        <Alert tone="danger">{error}</Alert>
      ) : (
        <div
          className={cn("w-full max-w-64 overflow-hidden rounded-xl border border-line bg-surface-sunken", shape === "tall" ? "aspect-[9/16] max-w-44" : "aspect-square")}
          aria-busy={!ready}
        >
          {ready && (
            // eslint-disable-next-line @next/next/no-img-element -- a picture made for this quote, held in memory
            <img src={ready.url} alt={`“${body}” on a card to share`} className="size-full object-cover" />
          )}
        </div>
      )}
      <div className="flex flex-wrap gap-2">
        {canShareFile && (
          <Button size="sm" onClick={share}>
            Share
          </Button>
        )}
        {ready && (
          <a
            href={ready.url}
            download={ready.file.name}
            className={cn(
              "inline-flex h-8 items-center rounded-full px-3.5 text-sm font-semibold",
              canShareFile ? "text-ink-muted hover:bg-surface-sunken hover:text-ink" : "bg-primary text-primary-ink",
            )}
          >
            Save picture
          </a>
        )}
        <Button size="sm" variant="ghost" onClick={onDone}>
          Done
        </Button>
      </div>
    </div>
  );
}

/**
 * Post your quote to a club's discussion of the book. It lands at the quote's place, so
 * members who haven't read that far aren't shown it.
 */
function PostToClubPanel({ quote, clubs, onDone }: { quote: Pick<Quote, "id" | "percent" | "place_label">; clubs: QuoteClub[]; onDone: () => void }) {
  const [state, action, pending] = useActionState<PostQuoteState, FormData>(postQuoteToClubAction, {});
  const posted = state.posted && clubs.find((c) => c.clubBookId === state.posted?.clubBookId);
  const place = placeText(quote.percent, quote.place_label);
  return (
    <div className="flex flex-col gap-3 rounded-xl border border-line p-3">
      {posted ? (
        <p className="text-sm text-ink" role="status">
          Posted to {posted.name}.{" "}
          <Link href={`/clubs/${posted.clubId}/books/${posted.clubBookId}`} className="font-medium text-accent hover:underline">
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

function PinButton({ quote }: { quote: Pick<Quote, "id" | "book_id" | "pinned"> }) {
  const [state, action] = useActionState<PinState, FormData>(pinQuoteAction, {});
  return (
    <form action={action} className="contents">
      <input type="hidden" name="quoteId" value={quote.id} />
      <input type="hidden" name="bookId" value={quote.book_id} />
      <input type="hidden" name="pin" value={quote.pinned ? "off" : "on"} />
      <Button type="submit" size="sm" variant="ghost" title="Pinned quotes lead your profile">
        {quote.pinned ? "Unpin" : "Pin to profile"}
      </Button>
      {state.error && (
        <span role="alert" className="basis-full text-xs text-danger">
          {state.error}
        </span>
      )}
    </form>
  );
}

function DeleteButton({ quote }: { quote: Pick<Quote, "id" | "book_id"> }) {
  const [asking, setAsking] = useState(false);
  if (!asking) {
    return (
      <Button size="sm" variant="ghost" onClick={() => setAsking(true)}>
        Delete
      </Button>
    );
  }
  return (
    <form action={deleteQuoteAction} className="flex items-center gap-1">
      <input type="hidden" name="quoteId" value={quote.id} />
      <input type="hidden" name="bookId" value={quote.book_id} />
      <span className="px-1 text-xs text-ink-muted">Delete this quote?</span>
      <Button type="submit" size="sm" variant="danger">
        Delete
      </Button>
      <Button size="sm" variant="ghost" onClick={() => setAsking(false)}>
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
    <li className={className}>
      <figure className="flex flex-col gap-2">
        <blockquote className="border-l-2 border-accent pl-3 font-display text-[17px] leading-relaxed whitespace-pre-line text-ink">“{body}”</blockquote>
        {note && <p className="pl-3.5 text-sm text-ink-muted">{note}</p>}
        <figcaption className="flex flex-wrap items-center gap-x-2 gap-y-1 pl-3.5 text-xs text-ink-faint">
          {who}
          {place && <span>{place}</span>}
          {quote.pinned && <Badge tone="accent">Pinned</Badge>}
          {quote.visibility === "private" && <Badge>Only me</Badge>}
        </figcaption>
        <div className="flex flex-wrap items-center gap-1 pl-1">
          <ShareQuoteButton text={quoteShareText(quote.body, source.title, source.authors)} />
          <Button size="sm" variant="ghost" aria-expanded={sharingCard} onClick={() => setSharingCard((open) => !open)}>
            Share as picture
          </Button>
          {clubs.length > 0 && (
            <Button size="sm" variant="ghost" aria-expanded={posting} onClick={() => setPosting((open) => !open)}>
              Post to club
            </Button>
          )}
          {quote.mine && book && (
            <Button size="sm" variant="ghost" onClick={() => setEditing(true)}>
              Edit
            </Button>
          )}
          {quote.mine && !book && editHref && (
            <Link href={editHref} className="inline-flex h-8 items-center rounded-full px-3.5 text-sm font-semibold text-ink-muted hover:bg-surface-sunken hover:text-ink">
              Edit
            </Link>
          )}
          {quote.mine && quote.visibility === "shelf" && <PinButton quote={quote} />}
          {quote.mine && <DeleteButton quote={quote} />}
          {!quote.mine && <ReportButton subjectType="quote" subjectId={quote.id} label="Report" />}
        </div>
        {sharingCard && <ShareCardPanel body={quote.body} source={source} onDone={() => setSharingCard(false)} />}
        {posting && clubs.length > 0 && <PostToClubPanel quote={quote} clubs={clubs} onDone={() => setPosting(false)} />}
      </figure>
    </li>
  );
}

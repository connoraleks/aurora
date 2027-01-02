"use client";

import { useId, useState, useTransition } from "react";
import { setClubBookDetailsAction, setClubBookStatusAction } from "@/app/(app)/clubs/actions";
import { ReadWhenFields } from "@/components/read-when-fields";
import { Star } from "@/components/star-rating";
import { AskFirstButton } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose } from "@/components/ui/dialog";
import { ErrorText } from "@/components/ui/error-text";
import { PencilIcon } from "@/components/ui/menu-icons";
import { PAST_WORDS, readWhen, type ReadWhen } from "@/domain/club-past-books";
import { DIDNT_SAVE } from "@/domain/shelve";

interface ShelfBook extends ReadWhen {
  clubBookId: string;
  title: string;
  favorite: boolean;
}

/** "★ Mar 2024" under a book the club finished. Nothing when neither is known. */
export function ClubBookWhen({ year, month, favorite }: ReadWhen & { favorite: boolean }) {
  const when = readWhen({ year, month });
  if (!when && !favorite) return null;
  return (
    <span className="flex items-center gap-1.5 text-xs text-ink-muted">
      {favorite && <Star fill={1} className="size-3.5" />}
      {[favorite && PAST_WORDS.favorite, when].filter(Boolean).join(" · ")}
    </span>
  );
}

/** A pencil, for a club's admins: when the club read the book, whether it's the favorite, or that it isn't the club's. */
export function ClubBookDetails({ clubId, book, today }: { clubId: string; book: ShelfBook; today: string }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        aria-label={`${PAST_WORDS.edit} ${book.title}`}
        title={PAST_WORDS.edit}
        className="tap-target -mr-2 grid size-9 shrink-0 place-items-center rounded-full text-ink-muted hover:bg-surface-sunken hover:text-ink"
      >
        <PencilIcon />
      </button>
      {open && <DetailsDialog clubId={clubId} book={book} today={today} onClose={() => setOpen(false)} />}
    </>
  );
}

function DetailsDialog({ clubId, book, today, onClose }: { clubId: string; book: ShelfBook; today: string; onClose: () => void }) {
  const id = useId();
  const [when, setWhen] = useState<ReadWhen>({ year: book.year, month: book.month });
  const [favorite, setFavorite] = useState(book.favorite);
  const [problem, setProblem] = useState<string | null>(null);
  const [saving, start] = useTransition();
  const save = () =>
    start(async () => {
      setProblem(null);
      const result = await setClubBookDetailsAction({ clubId, clubBookId: book.clubBookId, when, favorite }).catch(() => ({ error: DIDNT_SAVE }));
      if (result.error) setProblem(result.error);
      else onClose();
    });
  return (
    <Dialog titleId={`${id}-title`} onClose={onClose} className="max-w-md gap-5 overflow-y-auto pt-5 sm:px-6 sm:pt-6 sm:pb-6">
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col">
          <h2 id={`${id}-title`} className="font-display text-xl font-semibold tracking-tight break-words">
            {book.title}
          </h2>
          <p className="text-sm text-ink-muted">{PAST_WORDS.details}</p>
        </div>
        <DialogClose onClick={onClose} />
      </div>
      <div className="flex flex-col gap-2">
        <h3 className="text-sm font-medium">{PAST_WORDS.when}</h3>
        <ReadWhenFields title={book.title} when={when} today={today} onChange={setWhen} />
      </div>
      <label className="flex min-h-11 items-start gap-3">
        <input type="checkbox" checked={favorite} onChange={(e) => setFavorite(e.target.checked)} className="mt-0.5 size-5 shrink-0 accent-accent" />
        <span className="flex flex-col">
          <span className="font-medium">{PAST_WORDS.favorite}</span>
          <span className="text-sm text-ink-muted">{PAST_WORDS.favoriteHint}</span>
        </span>
      </label>
      {problem && <ErrorText>{problem}</ErrorText>}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <Button onClick={save} disabled={saving}>
          {PAST_WORDS.save}
        </Button>
        <AskFirstButton
          label={PAST_WORDS.remove}
          edge="end"
          question={PAST_WORDS.removeAsk(book.title)}
          detail={PAST_WORDS.removeDetail}
          confirmLabel={PAST_WORDS.remove}
          danger
          action={setClubBookStatusAction}
          fields={{ clubId, clubBookId: book.clubBookId, status: "remove" }}
        />
      </div>
    </Dialog>
  );
}

"use client";

import { useActionState, useState } from "react";
import { LibraryPicker } from "@/app/(app)/profile/customize/editor-parts";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { SectionCard } from "@/components/ui/section-card";
import { PICK_VOTE_DEFAULT_HOURS, PICK_VOTE_LENGTHS, PICK_VOTE_MAX, PICK_VOTE_MIN, PICK_VOTE_NOTE } from "@/domain/pick-vote";
import type { SpaceBook } from "@/domain/profile-space";
import { cn } from "@/lib/cn";
import { startPickVoteAction, type AskState } from "./actions";

/** Pick two to four books and how long friends have, then get the link. */
export function AskForm({ library }: { library: SpaceBook[] }) {
  const [picked, setPicked] = useState<SpaceBook[]>([]);
  const [hours, setHours] = useState<number>(PICK_VOTE_DEFAULT_HOURS);
  const [state, action] = useActionState<AskState, FormData>(startPickVoteAction, {});
  const full = picked.length >= PICK_VOTE_MAX;
  const slots = Math.max(PICK_VOTE_MIN, Math.min(PICK_VOTE_MAX, picked.length + (full ? 0 : 1)));
  return (
    <div className="grid grid-cols-[minmax(0,1fr)] gap-6 lg:grid-cols-2 lg:items-start">
      <SectionCard title="Your books" aside={<span className="text-sm text-ink-muted" aria-live="polite">{`${picked.length} of ${PICK_VOTE_MAX}`}</span>} className="gap-5">
        <ul className="grid grid-cols-4 gap-3">
          {Array.from({ length: slots }, (_, i) => picked[i]).map((book, i) => (
            <li key={book?.id ?? `empty-${i}`} className="flex min-w-0 flex-col items-center gap-1">
              {book ? (
                <>
                  <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
                  <Button size="sm" variant="ghost" aria-label={`Remove ${book.title}`} onClick={() => setPicked(picked.filter((b) => b.id !== book.id))}>
                    Remove
                  </Button>
                </>
              ) : (
                <div className="aspect-[2/3] w-full rounded-[6px] border border-dashed border-line-strong" aria-hidden />
              )}
            </li>
          ))}
        </ul>
        {full ? (
          <p className="text-sm text-ink-muted">That&apos;s four, the most a vote takes. Remove one to swap it.</p>
        ) : (
          // Scrolls by itself, so the button under it stays in reach on a phone.
          <div className="-m-1 max-h-80 overflow-y-auto overscroll-contain p-1">
            <LibraryPicker library={library} exclude={new Set(picked.map((b) => b.id))} onPick={(b) => setPicked([...picked, b])} label="Search your library for a book to vote on" />
          </div>
        )}
      </SectionCard>
      {/* Its own form, apart from the search box: Enter there must not send the vote. */}
      <form action={action}>
        <SectionCard title="How long friends have" className="gap-5">
          {picked.map((book) => (
            <input key={book.id} type="hidden" name="book" value={book.id} />
          ))}
          <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="How long friends have">
            {PICK_VOTE_LENGTHS.map((l) => (
              <label
                key={l.hours}
                className={cn(
                  "tap-target-y cursor-pointer rounded-full px-4 py-1.5 text-sm font-medium transition-colors has-focus-visible:ring-2 has-focus-visible:ring-accent",
                  hours === l.hours ? "bg-primary text-primary-ink" : "glass text-ink-muted hover:text-ink",
                )}
              >
                <input type="radio" name="hours" value={l.hours} checked={hours === l.hours} onChange={() => setHours(l.hours)} className="sr-only" />
                {l.label}
              </label>
            ))}
          </div>
          <p className="text-sm text-ink-muted">{PICK_VOTE_NOTE}</p>
          {state.error && <Alert tone="danger">{state.error}</Alert>}
          <Button type="submit" size="lg" disabled={picked.length < PICK_VOTE_MIN}>
            {picked.length < PICK_VOTE_MIN ? `Pick at least ${PICK_VOTE_MIN} books` : "Get the link"}
          </Button>
        </SectionCard>
      </form>
    </div>
  );
}

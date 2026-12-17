"use client";

import Link from "next/link";
import { useActionState, useEffect, useRef } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { TAGS_PER_BOOK, TAG_MAX, type TagCount, tagSuggestions } from "@/domain/book-tags";
import { addBookTagAction, removeBookTagAction, type TagFormState } from "../tag-actions";

/**
 * What the Tags row on a book's page unfolds to: this copy's tags (each opens the Library
 * showing the books that carry it, with a button to take it off), tags you already use to add
 * with one tap, and a box for a new one. Same as BookTagsRow in the iPhone app.
 */
export function TagsEditor({ entryId, bookId, tags, mine }: { entryId: string; bookId: string; tags: string[]; mine: TagCount[] }) {
  const [state, action, pending] = useActionState<TagFormState, FormData>(addBookTagAction, {});
  const form = useRef<HTMLFormElement>(null);
  useEffect(() => {
    if (state.added) form.current?.reset();
  }, [state]);
  const full = tags.length >= TAGS_PER_BOOK;
  const suggestions = full ? [] : tagSuggestions(mine, tags);
  const hidden = (
    <>
      <input type="hidden" name="entryId" value={entryId} />
      <input type="hidden" name="bookId" value={bookId} />
    </>
  );

  return (
    <>
      <p className="text-sm text-ink-muted">Your own labels for this book, like comfort read or borrowed from Mom. Only you see them.</p>
      {tags.length > 0 && (
        <ul aria-label="This book's tags" className="flex flex-wrap gap-2">
          {tags.map((tag) => (
            <li key={tag} className="flex items-center rounded-full border border-line bg-surface-sunken text-sm text-ink">
              <Link href={`/shelf?tag=${encodeURIComponent(tag)}`} className="flex min-h-9 items-center rounded-l-full py-1 pr-1 pl-3.5 font-medium hover:text-accent" title={`See your books tagged ${tag}`}>
                {tag}
              </Link>
              <form action={removeBookTagAction} className="flex">
                {hidden}
                <input type="hidden" name="tag" value={tag} />
                <button type="submit" aria-label={`Remove tag ${tag}`} className="flex min-h-9 min-w-9 items-center justify-center rounded-r-full text-ink-muted hover:text-ink">
                  <svg aria-hidden viewBox="0 0 24 24" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                    <path d="M7 7l10 10M17 7L7 17" />
                  </svg>
                </button>
              </form>
            </li>
          ))}
        </ul>
      )}
      {suggestions.length > 0 && (
        <div className="flex flex-col gap-1.5">
          <p className="text-xs text-ink-faint">Tags you use</p>
          <ul className="flex flex-wrap gap-2">
            {suggestions.map((tag) => (
              <li key={tag}>
                <form action={action}>
                  {hidden}
                  <input type="hidden" name="tag" value={tag} />
                  <Button type="submit" size="sm" variant="secondary" disabled={pending}>
                    + {tag}
                  </Button>
                </form>
              </li>
            ))}
          </ul>
        </div>
      )}
      {full ? (
        <p className="text-sm text-ink-muted">That&apos;s {TAGS_PER_BOOK} tags, the most a book can have. Take one off to add another.</p>
      ) : (
        <form ref={form} action={action} className="flex max-w-sm gap-2">
          {hidden}
          <Input name="tag" placeholder="New tag" maxLength={TAG_MAX} required aria-label="New tag" autoComplete="off" className="h-10 min-w-0" />
          <Button type="submit" size="sm" disabled={pending} className="h-10 shrink-0">
            {pending ? "Adding…" : "Add tag"}
          </Button>
        </form>
      )}
      {state.error && (
        <p role="alert" className="text-sm text-danger">
          {state.error}
        </p>
      )}
    </>
  );
}

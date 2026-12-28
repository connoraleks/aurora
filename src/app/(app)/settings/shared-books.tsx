"use client";

import { useState } from "react";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { BOOK_LENDING_COPY, pausedText, sharedText } from "@/domain/book-lending";
import type { SharedBook } from "@/domain/book-lending-answers";
import { stopSharingAction } from "../clubs/[clubId]/library/actions";

/**
 * "Books you share": each one, in whichever clubs, and the button that ends it. Also those a club
 * can't open right now, which its library doesn't show. SharedBooksSection on iPhone.
 */
export function SharedBooks({ books }: { books: readonly SharedBook[] }) {
  const [stopping, setStopping] = useState<string | null>(null);
  return (
    <div id="shared-books" className="flex scroll-mt-40 flex-col gap-1 border-t border-line pt-5">
      <h3 className="text-sm font-medium text-ink">Books you share</h3>
      <ul className="flex flex-col divide-y divide-line">
        {books.map((book) => {
          const paused = pausedText(book.paused);
          return (
            <li key={book.id} className="flex flex-wrap items-center gap-x-3 gap-y-2 py-3">
              <div className="flex min-w-0 flex-1 basis-48 flex-col">
                <span className="break-words font-medium text-ink">{book.title}</span>
                <span className="break-words text-sm text-ink-muted">{sharedText(book)}</span>
                {paused && <span className="text-sm text-ink-muted">{paused}</span>}
              </div>
              {stopping === book.id ? (
                <AskFirst
                  question={`Stop sharing ${book.title}?`}
                  detail={BOOK_LENDING_COPY.stopDetail}
                  confirmLabel="Stop sharing"
                  danger
                  action={stopSharingAction}
                  fields={{ file: book.id }}
                  onCancel={() => setStopping(null)}
                />
              ) : (
                <Button size="sm" variant="secondary" onClick={() => setStopping(book.id)} aria-label={`Stop sharing ${book.title}`}>
                  Stop sharing
                </Button>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}

"use client";

import Link from "next/link";
import { useState } from "react";
import { BookMenu } from "@/components/book-menu";
import { MorphCover } from "@/components/cover-morph";
import { Avatar } from "@/components/ui/avatar";
import { LitBook } from "@/components/ui/book-cover";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { SHARED_SHOWN, sharedEmpty, sharedLine, sharedReaders, type SharedBook } from "@/domain/club-shared-books";
import { formatCount } from "@/domain/words";

export interface SharedReader {
  name: string;
  isYou: boolean;
  avatar_url: string | null;
}

/**
 * The books two or more members have finished, most readers first, with who read each. Four of
 * them, and the rest right here on "All 21". Who counts is club_room()'s to decide.
 */
export function SharedBooks({ books, total, members, readers }: { books: SharedBook[]; total: number; members: number; readers: Record<string, SharedReader> }) {
  const [all, setAll] = useState(false);
  const line = sharedLine(books, members);
  const shown = all ? books : books.slice(0, SHARED_SHOWN);
  return (
    <Card>
      <CardHeader>
        <CardTitle>Books in common</CardTitle>
        {books.length > SHARED_SHOWN && (
          <button type="button" aria-expanded={all} onClick={() => setAll(!all)} className="tap-target text-sm font-medium text-accent hover:underline">
            {all ? "Show fewer" : `All ${formatCount(total)}`}
          </button>
        )}
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        {books.length === 0 ? (
          <p className="text-sm text-ink-muted">{sharedEmpty(members)}</p>
        ) : (
          <ul className="grid grid-cols-4 gap-x-3 gap-y-4 sm:gap-x-4">
            {shown.map((book) => {
              const who = book.readers.flatMap((id) => (readers[id] ? [readers[id]] : []));
              return (
                <li key={book.id} className="flex flex-col gap-2.5">
                  <BookMenu bookId={book.id} title={book.title} compact>
                    <Link href={`/books/${book.id}`} title={book.title} className="block rounded-[6px]">
                      <LitBook>
                        <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
                      </LitBook>
                      <span className="sr-only">, read by {sharedReaders(who.map((r) => (r.isYou ? "you" : r.name)))}</span>
                    </Link>
                  </BookMenu>
                  {/* The link above says who. Four faces fit under a cover on a phone. */}
                  <span aria-hidden className="flex pl-0.5">
                    {who.slice(0, 4).map((r, i) => (
                      <Avatar key={i} name={r.name} src={r.avatar_url} size="xs" className="-ml-1 size-5.5! text-[0.6rem]! ring-2 max-[380px]:-ml-2 max-[380px]:size-4.5! ring-surface-raised first:ml-0" />
                    ))}
                  </span>
                </li>
              );
            })}
          </ul>
        )}
        {all && total > books.length && <p className="text-xs text-ink-faint">The {formatCount(books.length)} with the most readers.</p>}
        {line && (
          <p className="text-sm text-ink-muted">
            {line.text}{" "}
            <Link href={`/books/${line.book.id}`} className="font-semibold text-ink hover:text-accent">
              {line.book.title}
            </Link>
          </p>
        )}
      </CardBody>
    </Card>
  );
}

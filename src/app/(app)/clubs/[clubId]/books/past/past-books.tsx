"use client";

import { useRouter } from "next/navigation";
import { useRef, useState, useTransition } from "react";
import { addPastClubBooksAction } from "@/app/(app)/clubs/actions";
import { BookBox, catalogPick, GoogleBooksCredit, PickList, PickRow, SearchSays, useBookSearch } from "@/components/find-book";
import { ReadWhenFields } from "@/components/read-when-fields";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { Field } from "@/components/ui/field";
import { candidateKey, type BookCandidate } from "@/domain/book-search";
import { PAST_AT_ONCE, PAST_WORDS, pastBookKey, readByLine, type ReadWhen } from "@/domain/club-past-books";
import type { SharedBook } from "@/domain/club-shared-books";
import { DIDNT_SAVE } from "@/domain/shelve";

interface Picked {
  title: string;
  authors: string[];
  cover: string | null;
  /** What the server takes: a book we have, or one from the catalog. */
  book: { id: string } | BookCandidate;
  when: ReadWhen;
}

/**
 * Find a book and pick it, as often as the club has books to remember: each waits under the box
 * with the year the club read it, and one button puts them all on the shelf. Below, the books
 * several members have read, one tap each. Leaving with books picked asks first (UnsavedTextGuard).
 * `shelf` and `current` are what the club has already, as their pastBookKey.
 */
export function PastBooks({ clubId, shelf, current, ideas, today }: { clubId: string; shelf: string[]; current: string | null; ideas: SharedBook[]; today: string }) {
  const router = useRouter();
  const box = useRef<HTMLInputElement>(null);
  const [text, setText] = useState("");
  const [picked, setPicked] = useState<Picked[]>([]);
  const [problem, setProblem] = useState<string | null>(null);
  const [adding, start] = useTransition();
  const search = useBookSearch(text);

  type Named = Pick<Picked, "title" | "authors">;
  const same = (book: Named) => (p: Named) => pastBookKey(p) === pastBookKey(book);
  const has = (book: Named) => (current === pastBookKey(book) ? PAST_WORDS.reading : shelf.includes(pastBookKey(book)) ? PAST_WORDS.onShelf : null);
  const full = picked.length >= PAST_AT_ONCE;

  const pick = (book: Omit<Picked, "when">) => {
    setProblem(full ? PAST_WORDS.tooMany : null);
    if (full || picked.some(same(book))) return;
    setPicked([...picked, { ...book, when: { year: null, month: null } }]);
  };
  const leaveOut = (book: Named) => {
    setProblem(null);
    setPicked(picked.filter((p) => !same(book)(p)));
  };
  const add = () =>
    start(async () => {
      setProblem(null);
      const result = await addPastClubBooksAction(
        clubId,
        picked.map((p) => ({ book: p.book, when: p.when })),
      ).catch(() => ({ error: DIDNT_SAVE }));
      if (result.error) setProblem(result.error);
      // Back goes to where you came from, not to this page again.
      else router.replace(`/clubs/${clubId}/books#finished`);
    });

  const left = ideas.filter((idea) => !picked.some(same(idea)));
  return (
    <div className="flex flex-col gap-6" data-unsaved={picked.length > 0 ? PAST_WORDS.leave(picked.length) : undefined}>
      <Field label="Find a book">{(props) => <BookBox {...props} ref={box} value={text} onChange={(e) => setText(e.target.value)} />}</Field>

      {(search.typed || search.books.length > 0) && (
        <Card>
          <CardBody className="flex flex-col gap-1">
            <PickList>
              {search.books.map((book) => {
                const there = has(book);
                const on = picked.some(same(book));
                return (
                  <PickRow
                    key={candidateKey(book)}
                    {...catalogPick(book)}
                    action={there ?? (on ? PAST_WORDS.taken : PAST_WORDS.pick)}
                    on={on}
                    onPick={
                      there
                        ? undefined
                        : on
                          ? () => leaveOut(book)
                          : () => {
                              pick({ title: book.title, authors: book.authors, cover: book.coverUrl, book });
                              // Ready for the next one.
                              if (!full) setText("");
                              box.current?.focus();
                            }
                    }
                  />
                );
              })}
            </PickList>
            <SearchSays search={search} found={search.books.length} />
            <GoogleBooksCredit books={search.books} />
          </CardBody>
        </Card>
      )}

      {picked.length > 0 && (
        <Card className="animate-settle-in">
          <CardHeader>
            <CardTitle>{PAST_WORDS.picked}</CardTitle>
          </CardHeader>
          <CardBody className="flex flex-col gap-4">
            <p className="text-sm text-ink-muted">{PAST_WORDS.pickedHint}</p>
            <ul className="flex flex-col divide-y divide-line">
              {picked.map((p, i) => (
                <li key={pastBookKey(p)} className="flex animate-settle-in items-start gap-3 py-3 first:pt-0">
                  <BookCover title={p.title} authors={p.authors} src={p.cover} className="w-11" />
                  <div className="flex min-w-0 flex-1 flex-col gap-2">
                    <div className="flex items-start justify-between gap-3">
                      <span className="flex min-w-0 flex-col">
                        <span className="font-medium break-words">{p.title}</span>
                        <span className="truncate text-sm text-ink-muted">{p.authors.join(", ")}</span>
                      </span>
                      <Button size="sm" variant="ghost" edge="end" aria-label={`${PAST_WORDS.unpick} ${p.title}`} onClick={() => leaveOut(p)}>
                        {PAST_WORDS.unpick}
                      </Button>
                    </div>
                    <ReadWhenFields title={p.title} when={p.when} today={today} onChange={(when) => setPicked(picked.map((q, j) => (j === i ? { ...q, when } : q)))} />
                  </div>
                </li>
              ))}
            </ul>
            {problem && <Alert tone="danger">{problem}</Alert>}
            <Button size="lg" className="w-full sm:w-auto sm:self-start" onClick={add} disabled={adding}>
              {PAST_WORDS.add(picked.length)}
            </Button>
          </CardBody>
        </Card>
      )}

      {!search.typed && left.length > 0 && (
        <Card>
          <CardBody className="flex flex-col gap-1">
            <PickList title={PAST_WORDS.ideas}>
              {left.map((idea) => (
                <PickRow
                  key={idea.id}
                  book={{ title: idea.title, authors: idea.authors, cover: idea.cover_url }}
                  note={readByLine(idea.readers.length)}
                  action={PAST_WORDS.pick}
                  onPick={() => pick({ title: idea.title, authors: idea.authors, cover: idea.cover_url, book: { id: idea.id } })}
                />
              ))}
            </PickList>
          </CardBody>
        </Card>
      )}
    </div>
  );
}

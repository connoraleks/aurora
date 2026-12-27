"use client";

import Link from "next/link";
import { useId, useState, useTransition } from "react";
import { removeShelfGoalAction, saveShelfGoalAction, type FinishState } from "@/app/(app)/goals/actions";
import { BookMenu } from "@/components/book-menu";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { latestFinishBy } from "@/domain/finish-by";
import { countFinished, goalOrder, shelfGoalLine, shelfGoalPace, type ShelfGoal } from "@/domain/shelf-goals";
import { cn } from "@/lib/cn";

export interface ShelfGoalBook {
  /** The shelf entry's id. */
  id: string;
  bookId: string;
  title: string;
  authors: string[];
  cover: string | null;
  status: string;
}

interface Shelf {
  id: string;
  name: string;
  entryIds: string[];
}

const quietLink = "tap-target self-start text-sm text-ink-faint hover:text-ink";
const labelClass = "flex flex-col gap-1.5 text-sm font-medium text-ink";
/** Covers in a goal's row before the rest become "+4". */
const COVERS_SHOWN = 8;
/** With more books than this to pick from, a box to search them. */
const SEARCH_FROM = 10;

/** The Goals page's "Books to read" card: each shelf you want to read, and a way to add one. */
export function ShelfGoals({
  goals,
  shelves,
  books,
  today,
}: {
  goals: readonly ShelfGoal[];
  shelves: readonly Shelf[];
  /** Everything in the library. */
  books: readonly ShelfGoalBook[];
  today: string;
}) {
  // The shelf whose form is open, or "new".
  const [open, setOpen] = useState<string | null>(null);
  const byId = new Map(books.map((b) => [b.id, b]));
  const on = (shelf: Shelf) => shelf.entryIds.flatMap((id) => byId.get(id) ?? []);
  const shown = goals.flatMap((goal) => {
    const shelf = shelves.find((s) => s.id === goal.shelfId);
    return shelf ? [{ goal, shelf, onShelf: goalOrder(on(shelf)) }] : [];
  });
  const close = () => setOpen(null);
  const form = { books, today, onDone: close };

  return (
    <div className="flex flex-col gap-5">
      {shown.length === 0 && open !== "new" && (
        <p className="text-sm text-ink-muted">
          {books.length > 0
            ? "Pick the books you want to read next, or use one of your shelves, and watch the list fill up."
            : "Add some books to your library, then pick the ones you want to read."}
        </p>
      )}
      {shown.length > 0 && (
        <ul className="flex flex-col divide-y divide-line">
          {shown.map(({ goal, shelf, onShelf }) => {
            const count = countFinished(onShelf.map((b) => b.status));
            const pace = shelfGoalPace(count, goal.finishBy, today);
            const done = count.total > 0 && count.finished === count.total;
            return (
              <li key={shelf.id} className="flex flex-col gap-3 py-4 first:pt-0 last:pb-0">
                <div>
                  <Link href={`/shelf?shelf=${shelf.id}`} className="tap-target font-medium text-ink hover:underline">
                    {shelf.name}
                  </Link>
                  <p className={cn("text-sm", done ? "text-success" : "text-ink-muted")}>{shelfGoalLine(count, goal.finishBy, today)}</p>
                </div>
                {onShelf.length > 0 && (
                  <ul className="flex flex-wrap items-center gap-2.5">
                    {onShelf.slice(0, COVERS_SHOWN).map((book) => (
                      <li key={book.id}>
                        <BookMenu bookId={book.bookId} title={book.title} compact>
                          <Link href={`/books/${book.bookId}`} aria-label={book.status === "finished" ? `${book.title}, finished` : book.title} className="relative block">
                            <BookCover title={book.title} authors={book.authors} src={book.cover} className="w-12" />
                            {book.status === "finished" && (
                              <span aria-hidden className="absolute -right-1.5 -bottom-1.5 flex size-5 items-center justify-center rounded-full bg-success text-bg">
                                <svg viewBox="0 0 24 24" className="size-3" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round">
                                  <path d="M5 12.5 10 17.5 19 7" />
                                </svg>
                              </span>
                            )}
                          </Link>
                        </BookMenu>
                      </li>
                    ))}
                    {onShelf.length > COVERS_SHOWN && <li className="text-sm text-ink-muted">+{onShelf.length - COVERS_SHOWN}</li>}
                  </ul>
                )}
                {pace && <p className="text-sm text-ink">{pace}</p>}
                {open === shelf.id ? (
                  <div className="flex animate-settle-in flex-col gap-3 border-t border-line pt-4">
                    <ShelfGoalForm {...form} goal={goal} shelf={shelf} />
                    <button type="button" onClick={close} className={quietLink}>
                      Cancel
                    </button>
                  </div>
                ) : (
                  <button type="button" onClick={() => setOpen(shelf.id)} aria-label={`Change ${shelf.name}`} className={quietLink}>
                    Change
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {open === "new" ? (
        <div className={cn("flex animate-settle-in flex-col gap-3", shown.length > 0 && "border-t border-line pt-5")}>
          <ShelfGoalForm {...form} shelves={shelves.filter((s) => s.entryIds.length > 0 && !goals.some((g) => g.shelfId === s.id))} />
          <button type="button" onClick={close} className={quietLink}>
            Cancel
          </button>
        </div>
      ) : (
        books.length > 0 && (
          <Button type="button" size="sm" variant="secondary" className="self-start" onClick={() => setOpen("new")}>
            {shown.length > 0 ? "Add another list" : "Pick books"}
          </Button>
        )
      )}
    </div>
  );
}

/** Which books, and by when. A new goal picks its books (they go on a new shelf) or uses a shelf there is. */
function ShelfGoalForm({
  goal,
  shelf,
  shelves = [],
  books,
  today,
  onDone,
}: {
  goal?: ShelfGoal;
  shelf?: Shelf;
  /** For a new goal: the shelves it could use. */
  shelves?: readonly Shelf[];
  books: readonly ShelfGoalBook[];
  today: string;
  onDone: () => void;
}) {
  const id = useId();
  const [pending, start] = useTransition();
  const [error, setError] = useState<string>();
  const [use, setUse] = useState("");
  const [name, setName] = useState("");
  const [day, setDay] = useState(goal?.finishBy ?? "");
  const [picked, setPicked] = useState<ReadonlySet<string>>(new Set(shelf?.entryIds));
  const [query, setQuery] = useState("");

  const used = shelves.find((s) => s.id === use);
  const onShelf = new Set(shelf?.entryIds);
  // What's on the list already, then what's still ahead: reading now, then want to read.
  const rank = (b: ShelfGoalBook) => (onShelf.has(b.id) ? 0 : b.status === "reading" ? 1 : b.status === "want_to_read" ? 2 : 3);
  const choices = books.filter((b) => rank(b) < 3).sort((a, b) => rank(a) - rank(b));
  const needle = query.trim().toLowerCase();
  const found = choices.filter((b) => !needle || [b.title, ...b.authors].some((t) => t.toLowerCase().includes(needle)));
  const count = countFinished(books.filter((b) => (used ? used.entryIds.includes(b.id) : picked.has(b.id))).map((b) => b.status));
  const pace = shelfGoalPace(count, day || null, today);

  const run = (action: () => Promise<FinishState>) =>
    start(async () => {
      const result = await action();
      if (result.ok) onDone();
      else setError(result.error);
    });
  const save = () => run(() => saveShelfGoalAction({ shelfId: shelf?.id ?? used?.id ?? null, name, books: used ? null : [...picked], finishBy: day || null }));

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        save();
      }}
      className="flex flex-col gap-4"
    >
      {shelves.length > 0 && (
        <label className={labelClass}>
          Which books
          <select
            value={use}
            onChange={(e) => setUse(e.target.value)}
            className="h-10 w-full rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] font-normal text-ink transition-colors focus:border-focus"
          >
            <option value="">Books I pick</option>
            {shelves.map((s) => (
              <option key={s.id} value={s.id}>
                Everything on {s.name}
              </option>
            ))}
          </select>
        </label>
      )}
      {!shelf && !used && (
        <div className="flex flex-col gap-1.5">
          <label className={labelClass}>
            Name the list
            <Input value={name} onChange={(e) => setName(e.target.value)} placeholder="Winter reading" maxLength={60} required aria-describedby={`${id}-name`} className="font-normal" />
          </label>
          <p id={`${id}-name`} className="text-xs text-ink-muted">
            It becomes a shelf in your library. Friends who can see your library see the shelf, but not your goal.
          </p>
        </div>
      )}
      {!used && (
        <fieldset className="flex flex-col gap-2">
          <legend className="mb-1.5 text-sm font-medium text-ink">Books{picked.size > 0 ? ` (${picked.size})` : ""}</legend>
          {choices.length > SEARCH_FROM && (
            <Input type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search your library" aria-label="Search your library" />
          )}
          <ul className="max-h-72 divide-y divide-line overflow-y-auto rounded-xl border border-line">
            {found.map((book) => (
              <li key={book.id}>
                <label className="flex min-h-14 cursor-pointer items-center gap-3 px-3 py-2 hover:bg-surface-sunken">
                  <input
                    type="checkbox"
                    checked={picked.has(book.id)}
                    onChange={(e) => {
                      const next = new Set(picked);
                      if (e.target.checked) next.add(book.id);
                      else next.delete(book.id);
                      setPicked(next);
                    }}
                    className="size-5 shrink-0 accent-accent"
                  />
                  <BookCover title={book.title} authors={book.authors} src={book.cover} className="w-8" />
                  <span className="min-w-0 text-sm">
                    <span className="block truncate text-ink">{book.title}</span>
                    <span className="block truncate text-ink-muted">{book.status === "finished" ? "Finished" : book.authors.join(", ")}</span>
                  </span>
                </label>
              </li>
            ))}
            {found.length === 0 && (
              <li className="p-3 text-sm text-ink-muted">{needle ? "No matches in your library." : "Add books to Want to read and they show up here."}</li>
            )}
          </ul>
        </fieldset>
      )}
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-ink">
        <label htmlFor={`${id}-day`} className="font-medium">
          Finish by <span className="font-normal text-ink-muted">(optional)</span>
        </label>
        <Input
          id={`${id}-day`}
          type="date"
          min={today}
          max={latestFinishBy(today)}
          value={day}
          onChange={(e) => setDay(e.target.value)}
          style={{ width: "11rem" }}
        />
      </div>
      <p aria-live="polite" className={cn("text-sm text-ink-muted", !pace && "sr-only")}>
        {pace}
      </p>
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <Button type="submit" size="sm" disabled={pending || (!used && picked.size === 0)}>
          {pending ? "Saving…" : "Save"}
        </Button>
        {shelf && (
          <button type="button" disabled={pending} onClick={() => run(() => removeShelfGoalAction(shelf.id))} className="tap-target text-sm text-ink-faint hover:text-ink">
            Remove the goal
          </button>
        )}
      </div>
      {error && (
        <p role="alert" className="text-sm text-danger">
          {error}
        </p>
      )}
    </form>
  );
}

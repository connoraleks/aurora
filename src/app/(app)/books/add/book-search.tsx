"use client";

import { Chevron } from "@/components/ui/menu-icons";
import { createContext, useActionState, useContext, useEffect, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { knownLabel, type BookCandidate } from "@/domain/book-search";
import { useNoResultsSignal } from "@/lib/usage-client";
import { addBookAction, type FormState } from "../actions";

const selectClass = "h-10 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink";

/**
 * For an admin choosing the club's book: what the Reading now / Up next choice starts on, and
 * the title of the book the club is reading now (choosing another for Reading now finishes it).
 */
export const ClubPlacementContext = createContext<{ defaultStatus: "current" | "upcoming"; currentTitle: string | null }>({
  defaultStatus: "current",
  currentTitle: null,
});

export function ClubPlacementProvider({
  defaultStatus,
  currentTitle,
  children,
}: {
  defaultStatus: "current" | "upcoming";
  currentTitle: string | null;
  children: React.ReactNode;
}) {
  return <ClubPlacementContext.Provider value={{ defaultStatus, currentTitle }}>{children}</ClubPlacementContext.Provider>;
}

/** Where an added book goes: your shelf (with a status) or a club's list. */
export function PlacementFields({ clubId, roundId }: { clubId?: string; roundId?: string }) {
  if (clubId && roundId) {
    return (
      <>
        <input type="hidden" name="clubId" value={clubId} />
        <input type="hidden" name="roundId" value={roundId} />
        <Input name="pitch" maxLength={500} placeholder="Why this one? (optional)" aria-label="Pitch" className="h-10 w-64" />
      </>
    );
  }
  if (clubId) return <ClubStatusFields clubId={clubId} />;
  return <ShelfFields />;
}

/** Reading now or Up next. Replacing the book the club is reading now takes a tick to confirm. */
function ClubStatusFields({ clubId }: { clubId: string }) {
  const { defaultStatus, currentTitle } = useContext(ClubPlacementContext);
  const [status, setStatus] = useState<"current" | "upcoming">(defaultStatus);
  const replacing = status === "current" && currentTitle;
  return (
    <>
      <input type="hidden" name="clubId" value={clubId} />
      <select
        name="clubStatus"
        aria-label="Add as"
        value={status}
        onChange={(e) => setStatus(e.target.value === "upcoming" ? "upcoming" : "current")}
        className={selectClass}
      >
        <option value="upcoming">Up next</option>
        <option value="current">Reading now</option>
      </select>
      {replacing && (
        <label className="flex basis-full items-start gap-2 text-sm text-ink-muted">
          <input type="checkbox" required className="mt-0.5 size-5 shrink-0 accent-accent" />
          <span>
            Replace <span className="font-semibold text-ink">{currentTitle}</span>. It moves to the club&apos;s finished books.
          </span>
        </label>
      )}
    </>
  );
}

/**
 * Shelf status, and for a finished book when it was finished. Most books added as finished
 * were read long ago, so the default is "a while ago": no date, and no reading time today.
 */
function ShelfFields() {
  const [status, setStatus] = useState("reading");
  const [when, setWhen] = useState("earlier");
  const [today] = useState(() => new Date().toLocaleDateString("en-CA"));
  return (
    <>
      <select
        name="status"
        aria-label="Shelf"
        value={status}
        onChange={(e) => setStatus(e.target.value)}
        className={selectClass}
      >
        <option value="reading">Reading</option>
        <option value="want_to_read">Want to read</option>
        <option value="finished">Finished</option>
      </select>
      {status === "finished" &&
        (when === "date" ? (
          <>
            <input type="hidden" name="finishedWhen" value="earlier" />
            <Input type="date" name="finishedOn" max={today} required aria-label="Finished on" className="h-10 w-44" />
            <button type="button" onClick={() => setWhen("earlier")} className="text-sm text-ink-muted underline">
              Don&apos;t remember
            </button>
          </>
        ) : (
          <select
            name="finishedWhen"
            aria-label="When did you finish it?"
            value={when}
            onChange={(e) => setWhen(e.target.value)}
            className={selectClass}
          >
            <option value="earlier">A while ago</option>
            <option value="today">Today</option>
            <option value="date">On a date…</option>
          </select>
        ))}
    </>
  );
}

/**
 * `byHand` opens the by-hand form straight away (Search's "Add it by hand" already searched),
 * with `byHandTitle`, the words that found nothing, as the title.
 */
export function BookSearch({ clubId, roundId, byHand = false, byHandTitle = "" }: { clubId?: string; roundId?: string; byHand?: boolean; byHandTitle?: string }) {
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<BookCandidate[]>([]);
  const [searchStatus, setStatus] = useState<"idle" | "loading" | "error" | "done">("idle");
  const [state, action, pending] = useActionState<FormState, FormData>(addBookAction, {});

  useEffect(() => {
    const q = query.trim();
    if (q.length < 2) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      setStatus("loading");
      const get = async (suggest: boolean) => {
        const res = await fetch(`/api/v1/books/search?q=${encodeURIComponent(q)}${suggest ? "&suggest=1" : ""}`, { signal: controller.signal });
        if (!res.ok) throw new Error(String(res.status));
        return (await res.json()) as { results: BookCandidate[] };
      };
      // Instant matches from our own list of books first; the full catalog answer replaces them.
      let answered = false;
      get(true)
        .then((body) => {
          if (!answered && !controller.signal.aborted && body.results.length) setFound(body.results);
        })
        .catch(() => {});
      try {
        const body = await get(false);
        answered = true;
        setFound(body.results);
        setStatus("done");
      } catch (error) {
        if ((error as Error).name !== "AbortError") setStatus("error");
      }
    }, 200);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [query]);

  // Short queries don't search; hide whatever the last search showed.
  const active = query.trim().length >= 2;
  const status = active ? searchStatus : "idle";
  const results = active ? found : [];
  useNoResultsSignal("book", status === "done" && results.length === 0);

  return (
    <div className="flex flex-col gap-6">
      {state.error && <Alert tone="danger">{state.error}</Alert>}

      <Field label="Search by title, author or ISBN">
        {(props) => (
          <Input
            {...props}
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Piranesi, Susanna Clarke, 9781635575637…"
            autoFocus={!byHand}
          />
        )}
      </Field>

      <div aria-live="polite" className="flex flex-col gap-3">
        {status === "loading" && <p className="text-sm text-ink-muted">Searching…</p>}
        {status === "error" && <Alert tone="danger">Search isn&apos;t responding. Add the book by hand below.</Alert>}
        {status === "done" && results.length === 0 && (
          <p className="text-sm text-ink-muted">No matches. Try fewer words, or add it by hand below.</p>
        )}
        {results.length > 0 && (
          <ul className="flex flex-col divide-y divide-line glass rounded-2xl">
            {results.map((book) => (
              <li key={`${book.openLibraryId ?? book.googleBooksId}-${book.isbn13}`} className="flex gap-4 p-4">
                <BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-14" />
                <div className="flex min-w-0 flex-1 flex-col gap-1">
                  <span className="font-display font-semibold">{book.title}</span>
                  {book.subtitle && <span className="text-sm text-ink-muted">{book.subtitle}</span>}
                  <span className="text-sm text-ink-muted">
                    {[book.authors.join(", "), book.publishedYear, book.pageCount && `${book.pageCount} pages`]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                  {knownLabel(book) && <span className="text-sm font-medium text-ink">{knownLabel(book)}</span>}
                  <form action={action} className="mt-2 flex flex-wrap items-center gap-2">
                    <input type="hidden" name="candidate" value={JSON.stringify(book)} />
                    <PlacementFields clubId={clubId} roundId={roundId} />
                    <Button type="submit" size="sm" disabled={pending}>
                      {roundId ? "Nominate" : clubId ? "Choose for club" : "Add"}
                    </Button>
                  </form>
                </div>
              </li>
            ))}
          </ul>
        )}
        {results.some((book) => book.googleBooksId) && (
          <p className="text-xs text-ink-faint">
            Some results powered by{" "}
            <a href="https://books.google.com" target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
              Google
            </a>
            .
          </p>
        )}
      </div>

      <details className="group glass rounded-2xl p-4" open={byHand || undefined}>
        <summary className="flex cursor-pointer list-none items-center justify-between gap-3 text-sm font-medium [&::-webkit-details-marker]:hidden">
          Can&apos;t find it? Add it by hand
          <span className="transition-transform group-open:rotate-180">
            <Chevron />
          </span>
        </summary>
        <form action={action} className="mt-4 flex flex-col gap-4">
          <Field label="Title">{(props) => <Input {...props} name="title" required maxLength={500} defaultValue={byHandTitle} autoFocus={byHand} />}</Field>
          <Field label="Author">{(props) => <Input {...props} name="author" maxLength={200} />}</Field>
          <Field label="Pages" hint="Optional. Lets you log by page number.">
            {(props) => <Input {...props} name="pages" type="number" min={1} max={50000} inputMode="numeric" />}
          </Field>
          <div className="flex flex-wrap gap-2">
            <PlacementFields clubId={clubId} roundId={roundId} />
            <Button type="submit" disabled={pending}>
              {pending ? "Adding…" : "Add book"}
            </Button>
          </div>
        </form>
      </details>
    </div>
  );
}

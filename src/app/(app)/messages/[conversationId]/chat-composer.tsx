"use client";

import { useEffect, useRef, useState } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { Popover } from "@/components/ui/popover";
import { Input, Textarea } from "@/components/ui/field";
import { menuHeading, menuItem } from "@/components/ui/menu";
import { Cross } from "@/components/ui/menu-icons";
import { coverHint, MESSAGE_LIMIT, type ChatMessage, type ChatPlace } from "@/domain/chat";
import { wholePercent } from "@/domain/progress";
import { bestMatches, matchScore } from "@/domain/search";
import { cn } from "@/lib/cn";

/**
 * The box to write in. The book button ties a message to a book: whoever hasn't reached your
 * place in it sees that something is waiting, not the words. The book stays picked for the next
 * message, since one spoiler tends to follow another; the line above the box always says so.
 */
export function ChatComposer({
  name,
  books,
  reply,
  onCancelReply,
  onSend,
}: {
  name: string;
  books: ChatPlace[];
  reply: ChatMessage | null;
  onCancelReply: () => void;
  onSend: (body: string, book: ChatPlace | null) => void;
}) {
  const [body, setBody] = useState("");
  const [picked, setPicked] = useState<string | null>(null);
  const box = useRef<HTMLTextAreaElement>(null);
  const book = books.find((b) => b.id === picked) ?? null;
  const ready = body.trim().length > 0;

  useEffect(() => {
    if (reply) box.current?.focus();
  }, [reply]);

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        if (!ready) return;
        onSend(body.trim(), book);
        setBody("");
        box.current?.focus();
      }}
      className="flex flex-col gap-2 border-t border-line pt-3 pb-[max(1rem,env(safe-area-inset-bottom))]"
    >
      {reply && (
        <Strip label="Stop replying" onClear={onCancelReply}>
          <span className="font-medium text-ink">Replying to {reply.author?.display_name ?? "Former member"}</span>
          <span className="truncate">{reply.body}</span>
        </Strip>
      )}
      {book && (
        <Strip label={`Not about ${book.title}`} onClear={() => setPicked(null)}>
          <span className="truncate font-medium text-ink">About {book.title}</span>
          <span>{coverHint(book.percent)}</span>
        </Strip>
      )}
      <div className="flex items-end gap-2">
        {books.length > 0 && (
          <BookButton books={books} picked={book} onPick={setPicked} />
        )}
        <div className="relative flex min-w-0 flex-1">
          <Textarea
            ref={box}
            name="message"
            value={body}
            onChange={(e) => setBody(e.target.value)}
            // Return sends where there's a keyboard; on a phone it starts a new line, as in the iPhone app.
            onKeyDown={(e) => {
              if (e.key !== "Enter" || e.shiftKey || e.nativeEvent.isComposing || !window.matchMedia("(pointer: fine)").matches) return;
              e.preventDefault();
              e.currentTarget.form?.requestSubmit();
            }}
            rows={1}
            maxLength={MESSAGE_LIMIT}
            placeholder="Message"
            aria-label={`Message ${name}`}
            className={cn("field-sizing-content max-h-40 min-h-11! flex-1 resize-none rounded-[22px]! py-2.5!", ready && "pr-12!")}
          />
          {/* Comes with the first letter, so an empty box is all box. */}
          {ready && (
            <button
              type="submit"
              aria-label="Send"
              className="tap-target absolute! right-1 bottom-1 grid size-9 animate-pop-in place-items-center rounded-full bg-primary text-primary-ink transition-[scale] active:scale-95"
            >
              <svg aria-hidden viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M12 19V5M5.5 11.5 12 5l6.5 6.5" />
              </svg>
            </button>
          )}
        </div>
      </div>
    </form>
  );
}

/** More books than fit the menu at a glance: a search box goes over them. */
const SEARCH_FROM = 8;

function BookButton({ books, picked, onPick }: { books: ChatPlace[]; picked: ChatPlace | null; onPick: (id: string | null) => void }) {
  const long = books.length >= SEARCH_FROM;
  return (
    <Popover
      ariaLabel={picked ? `About ${picked.title}. Change the book` : "Say which book this is about"}
      align="left"
      floating
      menu={!long}
      panelClassName="w-72"
      buttonClassName={cn(
        "grid size-11 shrink-0 place-items-center rounded-full border transition-colors",
        picked ? "border-transparent bg-accent-soft text-accent" : "border-line text-ink-muted hover:border-line-strong hover:text-ink",
      )}
      label={
        <svg aria-hidden viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 6.5C10 5 7 4.5 3.5 5v13.5C7 18 10 18.5 12 20c2-1.5 5-2 8.5-1.5V5C17 4.5 14 5 12 6.5zM12 6.5V20" />
        </svg>
      }
    >
      <p className={menuHeading}>Which book is this about?</p>
      {long ? <SearchedBooks books={books} picked={picked} onPick={onPick} /> : <BookRows books={books} picked={picked} onPick={onPick} />}
    </Popover>
  );
}

/** A box, then the books that fit it. Mounted as the menu opens, so each opening starts with them all. */
function SearchedBooks({ books, picked, onPick }: { books: ChatPlace[]; picked: ChatPlace | null; onPick: (id: string | null) => void }) {
  const [query, setQuery] = useState("");
  const shown = query.trim() ? bestMatches(query, books, (b) => matchScore(query, b.title, b.authors), books.length) : books;
  return (
    <>
      <Input
        type="search"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
        placeholder="Search these books"
        aria-label="Search these books"
        autoComplete="off"
        className="mb-1 shrink-0"
      />
      {shown.length > 0 ? (
        <div role="menu" aria-label="Which book is this about?" className="flex shrink-0 flex-col gap-0.5">
          <BookRows books={shown} picked={picked} onPick={onPick} />
        </div>
      ) : (
        <p className="px-3 py-2 text-sm text-ink-muted">None of these books match that.</p>
      )}
    </>
  );
}

function BookRows({ books, picked, onPick }: { books: ChatPlace[]; picked: ChatPlace | null; onPick: (id: string | null) => void }) {
  return (
    <>
      {books.map((b) => (
        <button key={b.id} type="button" role="menuitemradio" aria-checked={picked?.id === b.id} data-menu-close onClick={() => onPick(b.id)} className={menuItem}>
          <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-8" />
          <span className="flex min-w-0 flex-1 flex-col">
            <span className="truncate font-medium">{b.title}</span>
            <span className="text-xs text-ink-muted">{b.percent >= 100 ? "You've finished it" : b.percent > 0 ? `You're at ${wholePercent(b.percent)}%` : "Not started"}</span>
          </span>
          {picked?.id === b.id && <span aria-hidden>✓</span>}
        </button>
      ))}
      {picked && (
        <button type="button" role="menuitem" data-menu-close onClick={() => onPick(null)} className={menuItem}>
          Not about a book
        </button>
      )}
    </>
  );
}

/** A line above the box about the message being written, with a way to take it off. */
function Strip({ label, onClear, children }: { label: string; onClear: () => void; children: React.ReactNode }) {
  return (
    <div className="flex animate-settle-in items-center gap-2 rounded-xl bg-surface-sunken py-1.5 pr-1.5 pl-3.5 text-xs text-ink-muted">
      <span className="flex min-w-0 flex-1 flex-col">{children}</span>
      <button type="button" aria-label={label} onClick={onClear} className="tap-target grid size-8 shrink-0 place-items-center rounded-full hover:bg-surface-sunken hover:text-ink">
        <Cross strokeWidth={1.6} />
      </button>
    </div>
  );
}

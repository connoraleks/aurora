import Link from "next/link";
import type { ReactNode } from "react";
import { PresenceAvatar } from "@/components/reading-now";
import { BookCover } from "@/components/ui/book-cover";
import { MorphCover } from "@/components/cover-morph";
import { chipCaption, statusLine, statusOf, type FriendStatus } from "@/domain/friend-status";
import { cn } from "@/lib/cn";
import type { BookRow, PersonSummary } from "@/lib/data";
import { BookMenu } from "@/components/book-menu";
import { FriendMenu } from "@/components/friend-menu";
import { firstName } from "@/domain/words";

export type StatusBook = Pick<BookRow, "id" | "title" | "authors" | "cover_url">;
export type FriendStatuses = Map<string, FriendStatus<StatusBook>>;

/** The book a friend is on, or was on last. */
const bookOf = (status: FriendStatus<StatusBook>) => status.reading?.book ?? status.latest?.book ?? null;

/**
 * The top of Friends: every friend as a photo in one row you can swipe, whoever is reading
 * now first (green ring, the book's cover, how long), then by who was around last. "See all" and
 * the last chip open the full list, where search and suggestions are. Same as FriendsBar in
 * the iPhone app.
 */
export function FriendsBar({ friends, statuses }: { friends: PersonSummary[]; statuses: FriendStatuses }) {
  return (
    <section aria-labelledby="friends-heading" className="flex flex-col gap-2">
      <div className="flex items-baseline justify-between gap-3">
        <h1 id="friends-heading" className="font-display text-2xl font-semibold tracking-tight text-ink">
          Friends
        </h1>
        {friends.length > 0 && (
          <Link href="/friends/people" className="tap-target text-sm font-medium text-ink-muted hover:text-ink">
            See all {friends.length}
          </Link>
        )}
      </div>
      {/* One row to swipe on a phone; beside the timeline on a wide screen it is rows of six, so "Add" is never off the edge. */}
      <ul className="-mx-2 flex gap-1.5 overflow-x-auto px-2 pt-2 pb-1 lg:grid lg:grid-cols-6 lg:gap-x-0 lg:gap-y-2 lg:overflow-visible">
        {friends.map((p) => {
          const status = statusOf(statuses, p.id);
          const caption = chipCaption(status);
          return (
            <li key={p.id} className="shrink-0">
              <FriendMenu person={p} book={bookOf(status)}>
                <Link
                  href={`/people/${p.username}`}
                  className="flex w-16 flex-col items-center gap-1 rounded-2xl py-1 text-center hover:bg-surface-sunken lg:w-full"
                >
                  <span className="relative inline-flex">
                    <PresenceAvatar name={p.display_name} src={p.avatar_url} size="lg" reading={status.reading != null} />
                    {status.reading && (
                      <span className="absolute -right-2.5 -bottom-1.5 rounded-sm shadow-sm" aria-hidden>
                        <BookCover title={status.reading.book.title} authors={status.reading.book.authors} src={status.reading.book.cover_url} className="w-6" />
                      </span>
                    )}
                  </span>
                  <span className="mt-1 max-w-full truncate px-1 text-xs font-medium text-ink">{firstName(p.display_name)}</span>
                  <span className={cn("max-w-full truncate px-0.5 text-[11px] leading-4 tabular-nums", status.reading ? "font-medium text-success" : "text-ink-faint")}>
                    {caption ?? "\u00a0"}
                  </span>
                </Link>
              </FriendMenu>
            </li>
          );
        })}
        <li className="shrink-0">
          <Link
            href="/friends/people"
            aria-label="Add a friend"
            className="group flex w-16 flex-col items-center gap-1 rounded-2xl py-1 text-center lg:w-full"
          >
            <span className="flex size-14 items-center justify-center rounded-full border border-dashed border-line-strong text-ink-muted group-hover:border-ink-muted group-hover:text-ink">
              <svg viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden>
                <path d="M10 4.5v11M4.5 10h11" />
              </svg>
            </span>
            <span className="mt-1 text-xs font-medium text-ink-muted group-hover:text-ink">Add</span>
            {friends.length > 0 && (
              <span className="text-[11px] leading-4" aria-hidden>
                {"\u00a0"}
              </span>
            )}
          </Link>
        </li>
      </ul>
      {friends.length === 0 && <p className="text-sm text-ink-muted">Friends see your library and progress, even outside a club.</p>}
    </section>
  );
}

/**
 * A friend in the full list: what they're reading now (green), or their last progress, with
 * the book's cover. Their @username when there is nothing to show yet.
 */
export function FriendStatusRow({ person, status, children }: { person: PersonSummary; status: FriendStatus<StatusBook>; children?: ReactNode }) {
  const line = statusLine(status);
  const book = bookOf(status);
  return (
    <li className="flex items-center gap-3 py-3">
      <FriendMenu person={person} book={book} className="min-w-0 flex-1">
        <Link href={`/people/${person.username}`} className="flex items-center gap-3 hover:text-accent">
          <PresenceAvatar name={person.display_name} src={person.avatar_url} size="sm" reading={status.reading != null} />
          <span className="flex min-w-0 flex-col">
            <span className="truncate text-sm font-medium">{person.display_name}</span>
            <span className={cn("truncate text-xs", status.reading ? "text-success" : line ? "text-ink-muted" : "text-ink-faint")}>{line ?? `@${person.username}`}</span>
          </span>
        </Link>
      </FriendMenu>
      {book && (
        <BookMenu bookId={book.id} title={book.title} compact className="shrink-0">
          <Link href={`/books/${book.id}`} className="block" aria-label={book.title}>
            <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-8" />
          </Link>
        </BookMenu>
      )}
      {children && <span className="flex shrink-0 gap-1">{children}</span>}
    </li>
  );
}

import Link from "next/link";
import { CheerButtons } from "@/components/cheer-buttons";
import { ReplyIcon } from "@/components/reply-thread";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { displayText } from "@/domain/moderation";
import { replyLabel } from "@/domain/reviews";
import { shelfFeedFacts, shelfMoreCovers, shelfPath, type SharedShelf } from "@/domain/shelves";
import { firstName } from "@/domain/words";

/**
 * A shelf a friend shared, as one row in Friends > Activity: who, the shelf's name over its
 * first covers, how many of them you've read, the three cheers, and the newest reply. The
 * card and the replies open the shelf's own page. Same as ShelfActivityRow in the iPhone app.
 */
export function ShelfFeedRow({ shelf, viewerId, filterProfanity, time }: { shelf: SharedShelf; viewerId: string | null; filterProfanity: boolean; time: string }) {
  const href = shelfPath(shelf.id);
  const more = shelfMoreCovers(shelf);
  const last = shelf.reply_count > 0 ? shelf.last_reply : null;
  return (
    <li className="flex items-start gap-3 py-3 text-sm">
      <Link href={`/people/${shelf.owner.username}`} className="shrink-0" tabIndex={-1} aria-hidden>
        <Avatar name={shelf.owner.display_name} src={shelf.owner.avatar_url} className="size-10" />
      </Link>
      <span className="flex min-w-0 flex-1 flex-col gap-2">
        <span>
          <Link href={`/people/${shelf.owner.username}`} className="font-semibold text-ink hover:text-accent">
            {shelf.owner.display_name}
          </Link>{" "}
          <span className="text-ink-muted">shared a shelf</span>
        </span>
        <Link href={href} className="flex flex-col gap-2 rounded-2xl border border-line bg-surface-sunken p-3.5 hover:border-line-strong">
          <span className="font-display text-xl leading-tight font-semibold break-words text-ink">{shelf.name}</span>
          {shelf.books.length > 0 && (
            <span className="flex items-stretch gap-1.5" aria-hidden>
              {shelf.books.map((entry) => (
                <BookCover key={entry.book.id} title={entry.book.title} authors={entry.book.authors} src={entry.book.cover_url} className="w-9" />
              ))}
              {more && <span className="flex w-9 items-center justify-center rounded-md border border-dashed border-line-strong text-xs text-ink-faint tabular-nums">{more}</span>}
            </span>
          )}
          <span className="text-xs text-ink-muted">{shelfFeedFacts(shelf)}</span>
        </Link>
        <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
          <CheerButtons shelfId={shelf.id} cheers={shelf.cheers} viewerId={viewerId} />
          <Link href={`${href}#replies`} className="inline-flex items-center gap-1.5 text-sm font-medium text-accent hover:underline">
            <ReplyIcon />
            {replyLabel(shelf.reply_count)}
          </Link>
        </span>
        {last && (
          <Link href={`${href}#replies`} className="flex max-w-full min-w-0 items-baseline gap-1.5 self-start text-xs text-ink-faint hover:text-ink-muted">
            <span className="shrink-0 font-semibold text-ink-muted">{firstName(last.author_name)}</span>
            <span className="truncate">{displayText(last.body, filterProfanity)}</span>
          </Link>
        )}
        {shelf.shared_at && (
          <time dateTime={shelf.shared_at} className="text-xs text-ink-faint">
            {time}
          </time>
        )}
      </span>
    </li>
  );
}

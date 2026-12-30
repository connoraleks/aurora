import { BookCoverLink } from "@/components/book-links";
import { CheerButtons } from "@/components/cheer-buttons";
import { FeedLine, FeedLink, FeedRow, FeedTime } from "@/components/feed-row";
import { ProgressBar } from "@/components/ui/progress";
import { gainLabel, quoteFeedVerb } from "@/domain/friend-feed";
import { percentText } from "@/domain/progress";
import type { FriendActivity } from "@/lib/data";
import type { QuoteFeedItem } from "@/lib/quotes";

/** "Sam is 40% through Piranesi", how far that day took them, and cheers. ActivityRow in the iPhone app. */
export function ProgressFeedRow({ item, viewerId, time }: { item: FriendActivity & { gain: number | null }; viewerId: string | null; time: string }) {
  const { user, book, percent } = item;
  if (!user || !book) return null;
  const gain = gainLabel(item.gain, percent);
  const done = percent >= 100;
  return (
    <FeedRow picture={<BookCoverLink book={book} className="w-10" />}>
      <FeedLine user={user} did={done ? "finished" : `is ${percentText(percent)} through`}>
        <FeedLink href={`/books/${book.id}`}>{book.title}</FeedLink>
        {done && " 🎉"}
      </FeedLine>
      {!done && <ProgressBar value={percent} label={`${user.display_name}: ${percentText(percent)}`} className="h-1 max-w-56" />}
      <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <span className="text-xs text-ink-faint">
          <FeedTime at={item.created_at} time={time} />
          {gain && <span className="tabular-nums"> · {gain}</span>}
        </span>
        <CheerButtons eventId={item.id} cheers={item.cheers} viewerId={viewerId} />
      </span>
    </FeedRow>
  );
}

/** "Sam saved 2 quotes from Dune": opens the book where its quotes are. QuoteActivityRow in the iPhone app. */
export function QuoteFeedRow({ item, time }: { item: QuoteFeedItem; time: string }) {
  return (
    <FeedRow picture={<BookCoverLink book={item.book} at="#quotes" className="w-10" />}>
      <FeedLine user={item.user} did={quoteFeedVerb(item.count)}>
        <FeedLink href={`/books/${item.book.id}#quotes`}>{item.book.title}</FeedLink>
      </FeedLine>
      <FeedTime at={item.created_at} time={time} />
    </FeedRow>
  );
}

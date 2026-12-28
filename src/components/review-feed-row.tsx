import Link from "next/link";
import { BookMenu } from "@/components/book-menu";
import { ReviewBody } from "@/components/review-card";
import { Stars } from "@/components/star-rating";
import { BookCover } from "@/components/ui/book-cover";
import { reviewVerb, type ReviewCard, type ReviewReply } from "@/domain/reviews";

/**
 * A book a friend finished, rated or reviewed, as one row: who and what, the stars, what they
 * thought, the three cheers and the replies. In Friends > Activity and on the review's own
 * page (`replies` loaded, thread open). Same as ReviewActivityRow in the iPhone app.
 */
export function ReviewFeedRow({
  card,
  viewerId,
  filterProfanity,
  time,
  replies,
  as: Tag = "li",
}: {
  card: ReviewCard;
  viewerId: string | null;
  filterProfanity: boolean;
  time: string;
  /** The whole thread, on the review's own page. */
  replies?: ReviewReply[];
  as?: "li" | "div";
}) {
  const verb = reviewVerb(card);
  const mine = card.user.id === viewerId;
  return (
    <Tag className="flex items-start gap-3 py-3 text-sm">
      <BookMenu bookId={card.book.id} title={card.book.title} compact className="shrink-0">
        <Link href={`/books/${card.book.id}`} className="block" tabIndex={-1} aria-hidden>
          <BookCover title={card.book.title} authors={card.book.authors} src={card.book.cover_url} className="w-10" />
        </Link>
      </BookMenu>
      <span className="flex min-w-0 flex-1 flex-col gap-1.5">
        <span className="flex flex-wrap items-center gap-x-2 gap-y-1">
          <span>
            {mine ? (
              <span className="font-semibold text-ink">You</span>
            ) : (
              <Link href={`/people/${card.user.username}`} className="font-semibold text-ink hover:text-accent">
                {card.user.display_name}
              </Link>
            )}{" "}
            <span className="text-ink-muted">{verb}</span>{" "}
            <Link href={`/books/${card.book.id}`} className="font-semibold text-ink hover:text-accent">
              {card.book.title}
            </Link>
            {verb === "finished" && " 🎉"}
          </span>
          {card.rating != null && <Stars rating={card.rating} starClassName="size-3.5" />}
        </span>
        <ReviewBody
          card={card}
          viewerId={viewerId}
          filterProfanity={filterProfanity}
          time={
            <time dateTime={card.at} className="text-xs text-ink-faint">
              {time}
            </time>
          }
          replies={replies}
          startOpen={replies !== undefined}
        />
      </span>
    </Tag>
  );
}

import { BookCoverLink } from "@/components/book-links";
import { FeedLine, FeedLink, FeedRow, FeedTime } from "@/components/feed-row";
import { ReviewBody } from "@/components/review-card";
import { Stars } from "@/components/star-rating";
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
  as,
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
    <FeedRow as={as} picture={<BookCoverLink book={card.book} className="w-10" />}>
      <span className="flex flex-wrap items-center gap-x-2 gap-y-1">
        <FeedLine user={card.user} mine={mine} did={verb}>
          <FeedLink href={`/books/${card.book.id}`}>{card.book.title}</FeedLink>
          {verb === "finished" && " 🎉"}
        </FeedLine>
        {card.rating != null && <Stars rating={card.rating} starClassName="size-3.5" />}
      </span>
      <ReviewBody
        card={card}
        viewerId={viewerId}
        filterProfanity={filterProfanity}
        time={<FeedTime at={card.at} time={time} />}
        replies={replies}
        startOpen={replies !== undefined}
      />
    </FeedRow>
  );
}

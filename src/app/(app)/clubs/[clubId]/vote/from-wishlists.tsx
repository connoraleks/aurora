import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { WishedBook } from "@/components/wished-book";
import { cn } from "@/lib/cn";
import type { ClubDetail, WishlistOverlap } from "@/lib/data";
import { NominateOverlapButton } from "../wishlists/wishlist-forms";

/** Books the club wants, from the wishlists, each with what you can do about it. */
export function WishedBooks({
  books,
  club,
  lists,
  narrow = false,
  action,
}: {
  books: WishlistOverlap[];
  club: ClubDetail;
  lists: number;
  /** One column, on a page too narrow for two. */
  narrow?: boolean;
  action?: (book: WishlistOverlap) => React.ReactNode;
}) {
  return (
    <ul className={cn("grid grid-cols-1 gap-x-8", !narrow && "lg:grid-cols-2")}>
      {books.map((b) => (
        <li key={b.book_id} className="flex min-w-0 flex-wrap items-center gap-3 border-b border-line py-3">
          <WishedBook book={b} club={club} lists={lists} />
          {action && <span className="ml-auto shrink-0 empty:hidden">{action(b)}</span>}
        </li>
      ))}
    </ul>
  );
}

export function WishlistsLink({ club, mine }: { club: ClubDetail; mine: boolean }) {
  return (
    <ButtonLink href={`/clubs/${club.id}/wishlists`} size="sm" variant="ghost" edge="start" className="self-start">
      {mine ? "See everyone's wishlists" : "Bring your wishlist, and its books show here"}
    </ButtonLink>
  );
}

/**
 * The club's wishlists while a round takes nominations: on the vote's page, and in "Nominate a
 * book" before you type. `returns` goes back to the vote once a book is in.
 */
export function ChooseFromWishlists({
  club,
  roundId,
  books,
  lists,
  mine,
  canNominate,
  returns = false,
}: {
  club: ClubDetail;
  roundId: string;
  books: WishlistOverlap[];
  lists: number;
  mine: boolean;
  canNominate: boolean;
  returns?: boolean;
}) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{books.length > 0 && canNominate ? "Choose from your wishlists" : "On your wishlists"}</CardTitle>
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        {books.length > 0 ? (
          <WishedBooks
            books={books}
            club={club}
            lists={lists}
            narrow={returns}
            action={(b) =>
              canNominate && (
                <NominateOverlapButton
                  clubId={club.id}
                  roundId={roundId}
                  bookId={b.book_id}
                  title={b.title}
                  count={b.wanted_count}
                  returns={returns}
                />
              )
            }
          />
        ) : (
          <p className="text-sm text-ink-muted">
            {lists > 0 ? "Every book on them is already here or a club book." : "When members bring a list, its books show here."}
          </p>
        )}
        <WishlistsLink club={club} mine={mine} />
      </CardBody>
    </Card>
  );
}

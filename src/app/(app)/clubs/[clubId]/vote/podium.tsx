import Link from "next/link";
import { BookMenu } from "@/components/book-menu";
import { BookCover } from "@/components/ui/book-cover";
import { cn } from "@/lib/cn";
import type { NominationRow } from "@/lib/data";

/** A nominated book's cover, marked so it can fly from the ballot to the podium (ui/flights.tsx). */
export function VoteCover({ nomination, className }: { nomination: NominationRow; className?: string }) {
  const { book } = nomination;
  return (
    <span data-cover={nomination.id} className={cn("relative block shrink-0", className)}>
      <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
    </span>
  );
}

/** An order as it was sent: the first three up front, the rest under them. */
export function Podium({ order }: { order: NominationRow[] }) {
  const podium = order.slice(0, 3);
  const rest = order.slice(3);
  // Second, first, third, once there are three of them.
  const sides = podium.length === 3 ? ["order-2", "order-1", "order-3"] : [];
  return (
    <>
      <ol aria-label="Your first picks" className="flex w-full items-end justify-center gap-4">
        {podium.map((n, i) => (
          <li key={n.id} className={cn("relative flex min-w-0 flex-col items-center gap-2", i === 0 ? "w-32" : "w-22", sides[i])}>
            <BookMenu bookId={n.book.id} title={n.book.title} compact className="w-full">
              <Link href={`/books/${n.book.id}`} className="block">
                <VoteCover nomination={n} />
              </Link>
            </BookMenu>
            {/* As tall for each, so the covers stand on one line. */}
            <span data-enter className={cn("flex h-6 items-center font-display leading-none font-semibold", i === 0 ? "text-2xl text-accent" : "text-lg text-ink-faint")}>
              {i + 1}
            </span>
          </li>
        ))}
      </ol>
      {rest.length > 0 && (
        <ol data-enter aria-label="The rest of your order" start={4} className="flex flex-col gap-1 text-sm text-ink-muted">
          {rest.map((n, i) => (
            <li key={n.id}>
              {i + 4}. {n.book.title}
            </li>
          ))}
        </ol>
      )}
    </>
  );
}

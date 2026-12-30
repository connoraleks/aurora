import Link from "next/link";
import { GoogleBooksCredit } from "@/components/find-book";
import type { BookCandidate } from "@/domain/book-search";
import { byHandHref } from "@/domain/search";

/** Under what a search found: the way on when the book isn't there, and Google's credit when it's owed. */
export function BelowBooks({ q, books = [] }: { q: string; books?: readonly BookCandidate[] }) {
  return (
    <>
      <Link href={byHandHref(q)} className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
        Can&apos;t find it? Add it by hand
      </Link>
      <GoogleBooksCredit books={books} />
    </>
  );
}

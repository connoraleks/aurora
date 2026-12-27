import Link from "next/link";
import type { ReactNode } from "react";
import { PageHeading, TopBooks } from "@/components/profile-space";
import { Stars } from "@/components/star-rating";
import { BookCover, LitBook } from "@/components/ui/book-cover";
import { ProgressBar } from "@/components/ui/progress";
import type { SpaceBook } from "@/domain/profile-space";
import { finishedHeading, type PublicPage } from "@/domain/public-page";
import { firstName } from "@/domain/words";

/**
 * The books on a reader's public page: what they're reading, their Top 8 and their latest ones.
 * `linked`: for someone signed in, each book opens its page; without an account there's
 * nowhere to open it.
 */
export function PublicPageBooks({ page, linked = false }: { page: PublicPage; linked?: boolean }) {
  const first = firstName(page.name);
  const top = page.space.top_books;
  const cover = (book: SpaceBook, className: string) => (
    <MaybeLink book={book} linked={linked}>
      <LitBook>
        <BookCover title={book.title} authors={book.authors} src={book.cover_url} className={className} />
      </LitBook>
    </MaybeLink>
  );
  if (!page.reading.length && !top.length && !page.finished.length) {
    return <p className="glass rounded-2xl p-card text-sm text-ink-muted">{first} hasn&apos;t added any books yet.</p>;
  }
  return (
    <>
      {page.reading.length > 0 && (
        <section aria-labelledby="public-reading" className="flex flex-col gap-4">
          <PageHeading id="public-reading">Reading now</PageHeading>
          <ul className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {page.reading.map((b) => (
              <li key={b.id} className="glass flex items-center gap-4 rounded-2xl p-card">
                {cover(b, "w-16")}
                <div className="flex min-w-0 flex-1 flex-col gap-1">
                  <p className="font-page line-clamp-2 text-lg leading-tight font-semibold text-ink">{b.title}</p>
                  {b.authors[0] && <p className="truncate text-sm text-ink-muted">{b.authors[0]}</p>}
                  <div className="flex items-center gap-3 pt-1">
                    <ProgressBar value={b.percent} label={`${b.title}: ${b.percent}% read`} />
                    <span className="shrink-0 text-sm text-ink-muted tabular-nums">{b.percent}%</span>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        </section>
      )}
      {top.length > 0 && (
        <section aria-labelledby="public-top" className="flex flex-col gap-4">
          <PageHeading id="public-top">{first}&apos;s Top 8</PageHeading>
          <TopBooks books={top}>{(b) => cover(b, "w-full")}</TopBooks>
        </section>
      )}
      {page.finished.length > 0 && (
        <section aria-labelledby="public-finished" className="flex flex-col gap-4">
          <PageHeading id="public-finished">{finishedHeading(page)}</PageHeading>
          <ul className="grid grid-cols-4 gap-3 sm:grid-cols-8">
            {page.finished.map((b) => (
              <li key={b.id} className="flex min-w-0 flex-col items-center gap-2">
                {cover(b, "w-full")}
                {b.rating != null && <Stars rating={b.rating} starClassName="size-3" />}
              </li>
            ))}
          </ul>
        </section>
      )}
    </>
  );
}

function MaybeLink({ book, linked, children }: { book: SpaceBook; linked: boolean; children: ReactNode }) {
  if (!linked) return children;
  return (
    <Link href={`/books/${book.id}`} className="block shrink-0 rounded-[6px]" title={book.title}>
      {children}
    </Link>
  );
}

import Link from "next/link";
import type { ReactNode } from "react";
import { Wordmark } from "@/components/brand";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import type { ClubLook } from "@/domain/club-look";
import { SHOWING_OPEN, showingHeading, showingLine, showingPath, showingRest, type ClubShowing, type ShownBook } from "@/domain/club-showing";
import { SUPPORT_EMAIL } from "@/domain/site";
import { counted } from "@/domain/words";

/**
 * What a shared link opens (/join/CODE made with "Share" on a club's vote or Up next): the club,
 * the books, and the way in. It names no member, says nobody's suggestion and no vote.
 */
export function ShowingPage({
  code,
  clubId,
  clubName,
  look,
  members,
  showing,
  signedIn,
  isMember,
  joinForm,
  appLine,
}: {
  code: string;
  clubId: string;
  clubName: string;
  look: ClubLook;
  members: number;
  showing: ClubShowing;
  signedIn: boolean;
  isMember: boolean;
  joinForm: ReactNode;
  appLine: ReactNode;
}) {
  const rest = showingRest(showing);
  return (
    <div className="mx-auto flex min-h-dvh max-w-xl flex-col gap-8 px-5 py-6">
      <header className="flex items-center justify-between gap-4">
        <Wordmark href={signedIn ? "/home" : "/"} />
        {!signedIn && (
          <ButtonLink href={`/sign-in?next=${encodeURIComponent(`/join/${code}`)}`} variant="secondary" size="sm">
            Sign in
          </ButtonLink>
        )}
      </header>
      <main id="main" tabIndex={-1} className="flex flex-1 flex-col gap-6">
        <div className="flex items-center gap-4">
          <ClubEmblem look={look} clubName={clubName} size={64} decorative />
          <div className="flex min-w-0 flex-col gap-0.5">
            <p className="font-display text-xl font-semibold text-balance">{clubName}</p>
            <p className="text-sm text-ink-muted">{counted(members, "reader")}</p>
          </div>
        </div>
        <ClubMotto look={look} />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-4xl font-semibold tracking-tight text-balance">{showingHeading(clubName, showing)}</h1>
          <p className="text-ink-muted">{showingLine(showing)}</p>
        </div>
        {showing.books.length > 0 && (
          <Card>
            <ul aria-label="Books" className="flex flex-col divide-y divide-line px-card py-2">
              {showing.books.map((book) => (
                <BookRow key={book.id} book={book} linked={signedIn} />
              ))}
            </ul>
            {rest && <p className="px-card pb-card text-sm text-ink-muted">{rest}</p>}
          </Card>
        )}
        {isMember ? (
          <div className="flex flex-col gap-3">
            <ButtonLink href={showingPath(clubId, showing)} size="lg" className="w-full">
              {SHOWING_OPEN[showing.stage]}
            </ButtonLink>
            <p className="text-center text-sm text-ink-muted">You&rsquo;re already in this club.</p>
          </div>
        ) : (
          <>
            {joinForm}
            {appLine}
          </>
        )}
      </main>
      {!isMember && (
        <footer className="pb-6 text-sm text-ink-muted">
          <a href={`mailto:${SUPPORT_EMAIL}?subject=${encodeURIComponent(`Report: /join/${code}`)}`} className="tap-target underline underline-offset-4">
            Report this page
          </a>
        </footer>
      )}
    </div>
  );
}

/** A book's own page needs an account, so only someone signed in gets a link to it. */
function BookRow({ book, linked }: { book: ShownBook; linked: boolean }) {
  const words = (
    <>
      <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-14" />
      <span className="flex min-w-0 flex-col gap-0.5">
        <span className="font-semibold">{book.title}</span>
        {book.authors.length > 0 && <span className="text-sm text-ink-muted">{book.authors.join(", ")}</span>}
        {book.facts && <span className="text-sm text-ink-faint">{book.facts}</span>}
      </span>
    </>
  );
  return (
    <li>
      {linked ? (
        <Link href={`/books/${book.id}`} className="flex items-center gap-4 py-3.5 hover:text-accent">
          {words}
        </Link>
      ) : (
        <div className="flex items-center gap-4 py-3.5">{words}</div>
      )}
    </li>
  );
}

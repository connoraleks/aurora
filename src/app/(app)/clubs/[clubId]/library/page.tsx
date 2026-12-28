import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { BookMenu } from "@/components/book-menu";
import { ShelfPlank } from "@/components/shelf-look";
import { CoverShelf, ShelfTile } from "@/components/shelf-tile";
import { Stars } from "@/components/star-rating";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ProgressBar } from "@/components/ui/progress";
import { BOOK_LENDING_COPY, booksToBorrow, canBorrow, filesOf, lendingLabel } from "@/domain/book-lending";
import { countLabel } from "@/domain/bookcase";
import { clubReadLabel, editionsOf, freeBookLabel, LIBRARY_NOTE } from "@/domain/club-library";
import type { ShelfLabel } from "@/domain/shelf-label";
import { cn } from "@/lib/cn";
import { getClubFiles } from "@/lib/book-lending";
import { getClubLibrary, getLibraryCopies } from "@/lib/club-library";
import { getClub } from "@/lib/data";
import { getMyBookcaseLook } from "@/lib/profile-space";
import { getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { LibraryPanel } from "./library-panel";

export const metadata: Metadata = { title: "Club library" };

/**
 * The club's books in one place (the iPhone app's ClubLibraryView matches): the ones it's reading,
 * which each member opens from their own copy, the ones members lend each other, and free ones anyone
 * in it can open. `?book=` opens a book: beside the shelf on a laptop, in its place on a phone.
 */
export default async function ClubLibraryPage({ params, searchParams }: PageProps<"/clubs/[clubId]/library">) {
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, viewer, free, lending, myLook, timeZone] = await Promise.all([
    getClub(clubId),
    getViewer(),
    getClubLibrary(clubId),
    getClubFiles(clubId),
    getMyBookcaseLook(),
    getViewerTimeZone(),
  ]);
  if (!club || !viewer) notFound();
  // The club's current book first, then what's up next.
  const reads = club.currentBooks.filter((b) => b.status !== "finished").sort((a, b) => Number(b.status === "current") - Number(a.status === "current"));
  const members = club.members.map((m) => m.user_id);
  const toBorrow = booksToBorrow(lending.files);
  const copies = await getLibraryCopies([...new Set([...reads.map((b) => b.book.id), ...free.map((f) => f.book.id), ...toBorrow.map((b) => b.id)])], members);
  const mine = (bookId: string) => copies.find((c) => c.book_id === bookId && c.user_id === viewer.id) ?? null;
  const nameOf = (id: string) => club.members.find((m) => m.user_id === id)?.profile?.display_name ?? "Member";
  const readersOf = (bookId: string) =>
    copies.filter((c) => c.book_id === bookId && c.status === "reading" && c.user_id !== viewer.id).map((c) => nameOf(c.user_id));

  const openId = z.uuid().safeParse((await searchParams).book).data ?? null;
  const read = reads.find((b) => b.book.id === openId) ?? null;
  const freeBook = free.find((f) => f.book.id === openId) ?? null;
  const open = read?.book ?? freeBook?.book ?? toBorrow.find((b) => b.id === openId) ?? null;

  // A library has shelves: walnut for someone whose own bookcase has none.
  const look = myLook.shelf === "none" ? { shelf: "walnut" as const, back: "none" as const, edge: "labels" as const } : myLook;
  const library = `/clubs/${club.id}/library`;
  const tile = (book: { id: string; title: string; authors: string[]; cover_url: string | null }, label: ShelfLabel) => (
    <li key={book.id}>
      <ShelfPlank />
      <BookMenu bookId={book.id} title={book.title}>
        <ShelfTile
          href={`${library}?book=${book.id}`}
          book={book}
          label={label}
          edge={look.edge}
          glow={mine(book.id)?.status === "reading"}
          current={book.id === openId}
          below={<UnderTheBoard {...label} />}
        />
      </BookMenu>
    </li>
  );
  const columns = open ? "lg:grid-cols-4" : undefined;

  return (
    <>
      <div className={cn(open && "hidden lg:block")}>
        <PageHeader
          back={{ href: `/clubs/${club.id}`, label: club.name }}
          title="Club library"
          description={lending.canLend ? "What you're reading together, books to borrow, and free ones everyone here can open." : "What you're reading together, and free books everyone here can open."}
          actions={<ButtonLink href={`${library}/add`}>Add a free book</ButtonLink>}
        />
      </div>
      <div className={cn("grid grid-cols-1 gap-8", open && "lg:grid-cols-[minmax(0,1fr)_23rem] lg:items-start")}>
        <div className={cn("flex min-w-0 flex-col gap-10", open && "hidden lg:flex")}>
          <Section id="reading" title="The club is reading" count={reads.length}>
            {reads.length === 0 ? (
              <EmptyState title="No book picked yet">The club&apos;s next read stands here once an admin chooses it.</EmptyState>
            ) : (
              <CoverShelf look={look} className={columns}>
                {reads.map(({ book }) => tile(book, clubReadLabel(book.title, mine(book.id), undefined, canBorrow(filesOf(lending.files, book.id, viewer.id), viewer.id))))}
              </CoverShelf>
            )}
          </Section>
          {lending.canLend && (
            <Section id="borrow" title="To borrow" count={toBorrow.length}>
              {toBorrow.length === 0 ? (
                <EmptyState title="No books to borrow yet" action={<ButtonLink href="/support#borrowing" variant="secondary" size="sm">How to share a book</ButtonLink>}>
                  {BOOK_LENDING_COPY.empty}
                </EmptyState>
              ) : (
                <CoverShelf look={look} className={columns}>
                  {toBorrow.map((book) =>
                    tile(book, { number: null, title: book.title, second: { kind: "text", text: lendingLabel(filesOf(lending.files, book.id, viewer.id), viewer.id, timeZone) }, end: null }),
                  )}
                </CoverShelf>
              )}
            </Section>
          )}
          <Section id="free" title="Free for everyone" count={free.length}>
            {free.length === 0 ? (
              <EmptyState title="Nothing here yet" action={<ButtonLink href={`${library}/add`} variant="secondary" size="sm">Add a free book</ButtonLink>}>
                Classics with a free ebook or audiobook that everyone in the club can open.
              </EmptyState>
            ) : (
              <CoverShelf look={look} className={columns}>
                {free.map(({ book }) => tile(book, freeBookLabel(book.title, mine(book.id), readersOf(book.id), editionsOf(book))))}
              </CoverShelf>
            )}
          </Section>
          <p className="max-w-prose text-sm text-ink-muted">
            {lending.canLend ? BOOK_LENDING_COPY.libraryNote : LIBRARY_NOTE}
            {toBorrow.length > 0 && (
              <>
                {" "}
                <Link href="/support#borrowing" className="underline underline-offset-4">
                  How to share a book
                </Link>
              </>
            )}
          </p>
        </div>
        {open && (
          <aside aria-label={open.title} className="flex flex-col gap-4 lg:sticky lg:top-24">
            <Link href={library} className="tap-target inline-flex items-center gap-1.5 self-start text-sm font-medium text-ink-muted hover:text-ink lg:hidden">
              <span aria-hidden>←</span> Club library
            </Link>
            <LibraryPanel
              club={club}
              viewerId={viewer.id}
              bookId={open.id}
              read={read}
              free={freeBook}
              lent={lending.files}
              copies={copies}
              closeHref={library}
            />
          </aside>
        )}
      </div>
    </>
  );
}

/** On a thin shelf edge without names the label's second line stands on the page, under the board. */
function UnderTheBoard({ title, second }: ShelfLabel) {
  if (second.kind === "progress") return <ProgressBar value={second.percent} label={`${title} progress`} className="h-1" />;
  if (second.kind === "stars") return <Stars rating={second.rating} starClassName="size-3" />;
  return <span className="text-xs text-ink-muted">{second.text}</span>;
}

function Section({ id, title, count, children }: { id: string; title: string; count: number; children: React.ReactNode }) {
  return (
    <section aria-labelledby={`club-library-${id}`} className="flex flex-col gap-4">
      <div className="flex items-baseline justify-between gap-3">
        <h2 id={`club-library-${id}`} className="font-display text-xl font-semibold text-ink">
          {title}
        </h2>
        {count > 0 && <span className="text-sm text-ink-faint">{countLabel(count)}</span>}
      </div>
      {children}
    </section>
  );
}

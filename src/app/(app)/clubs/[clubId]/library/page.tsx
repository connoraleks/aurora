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
import { countLabel } from "@/domain/bookcase";
import { clubReadLabel, editionsOf, freeBookLabel, LIBRARY_NOTE } from "@/domain/club-library";
import type { ShelfLabel } from "@/domain/shelf-label";
import { cn } from "@/lib/cn";
import { getClubLibrary, getLibraryCopies } from "@/lib/club-library";
import { getClub } from "@/lib/data";
import { getMyBookcaseLook } from "@/lib/profile-space";
import { getViewer } from "@/lib/supabase/server";
import { LibraryPanel } from "./library-panel";

export const metadata: Metadata = { title: "Club library" };

/**
 * The club's books in one place (the iPhone app's ClubLibraryView matches): the ones it's reading,
 * which each member opens from their own copy, and free ones anyone in it can open. `?book=` opens
 * a book: beside the shelf on a laptop, in its place on a phone.
 */
export default async function ClubLibraryPage({ params, searchParams }: PageProps<"/clubs/[clubId]/library">) {
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, viewer, free, myLook] = await Promise.all([getClub(clubId), getViewer(), getClubLibrary(clubId), getMyBookcaseLook()]);
  if (!club || !viewer) notFound();
  // The club's current book first, then what's up next.
  const reads = club.currentBooks.filter((b) => b.status !== "finished").sort((a, b) => Number(b.status === "current") - Number(a.status === "current"));
  const members = club.members.map((m) => m.user_id);
  const copies = await getLibraryCopies([...new Set([...reads.map((b) => b.book.id), ...free.map((f) => f.book.id)])], members);
  const mine = (bookId: string) => copies.find((c) => c.book_id === bookId && c.user_id === viewer.id) ?? null;
  const nameOf = (id: string) => club.members.find((m) => m.user_id === id)?.profile?.display_name ?? "Member";
  const readersOf = (bookId: string) =>
    copies.filter((c) => c.book_id === bookId && c.status === "reading" && c.user_id !== viewer.id).map((c) => nameOf(c.user_id));

  const openId = z.uuid().safeParse((await searchParams).book).data ?? null;
  const read = reads.find((b) => b.book.id === openId) ?? null;
  const freeBook = free.find((f) => f.book.id === openId) ?? null;
  const open = read || freeBook;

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
          description="What you're reading together, and free books everyone here can open."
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
                {reads.map(({ book }) => tile(book, clubReadLabel(book.title, mine(book.id))))}
              </CoverShelf>
            )}
          </Section>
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
          <p className="max-w-prose text-sm text-ink-muted">{LIBRARY_NOTE}</p>
        </div>
        {open && (
          <aside aria-label={open.book.title} className="flex flex-col gap-4 lg:sticky lg:top-24">
            <Link href={library} className="tap-target inline-flex items-center gap-1.5 self-start text-sm font-medium text-ink-muted hover:text-ink lg:hidden">
              <span aria-hidden>←</span> Club library
            </Link>
            <LibraryPanel
              club={club}
              viewerId={viewer.id}
              read={read}
              free={freeBook}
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

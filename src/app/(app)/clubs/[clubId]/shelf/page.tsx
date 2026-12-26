import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { ShelfPlank } from "@/components/shelf-look";
import { CoverShelf, ShelfTile } from "@/components/shelf-tile";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { countLabel } from "@/domain/bookcase";
import { clubReadLabel, editionsOf, freeBookLabel, SHELF_NOTE } from "@/domain/club-shelf";
import type { ShelfLabel } from "@/domain/shelf-label";
import { cn } from "@/lib/cn";
import { getClubShelf, getShelfCopies } from "@/lib/club-shelf";
import { getClub } from "@/lib/data";
import { getMyBookcaseLook } from "@/lib/profile-space";
import { getViewer } from "@/lib/supabase/server";
import { ShelfPanel } from "./shelf-panel";

export const metadata: Metadata = { title: "Club shelf" };

/**
 * The club's books on one shelf (the iPhone app's ClubShelfView matches): the ones it's reading,
 * which each member opens from their own copy, and free ones anyone in it can open. `?book=` opens
 * a book: beside the shelf on a laptop, in its place on a phone.
 */
export default async function ClubShelfPage({ params, searchParams }: PageProps<"/clubs/[clubId]/shelf">) {
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, viewer, free, myLook] = await Promise.all([getClub(clubId), getViewer(), getClubShelf(clubId), getMyBookcaseLook()]);
  if (!club || !viewer) notFound();
  // The club's current book first, then what's up next.
  const reads = club.currentBooks.filter((b) => b.status !== "finished").sort((a, b) => Number(b.status === "current") - Number(a.status === "current"));
  const members = club.members.map((m) => m.user_id);
  const copies = await getShelfCopies([...new Set([...reads.map((b) => b.book.id), ...free.map((f) => f.book.id)])], members);
  const mine = (bookId: string) => copies.find((c) => c.book_id === bookId && c.user_id === viewer.id) ?? null;
  const nameOf = (id: string) => club.members.find((m) => m.user_id === id)?.profile?.display_name ?? "Member";
  const readersOf = (bookId: string) =>
    copies.filter((c) => c.book_id === bookId && c.status === "reading" && c.user_id !== viewer.id).map((c) => nameOf(c.user_id));

  const openId = z.uuid().safeParse((await searchParams).book).data ?? null;
  const read = reads.find((b) => b.book.id === openId) ?? null;
  const freeBook = free.find((f) => f.book.id === openId) ?? null;
  const open = read || freeBook;

  // The labels need a shelf's edge to sit on: walnut for someone whose own bookcase has none.
  const look = myLook.shelf === "none" ? { shelf: "walnut" as const, back: "none" as const } : myLook;
  const shelf = `/clubs/${club.id}/shelf`;
  const tile = (book: { id: string; title: string; authors: string[]; cover_url: string | null }, label: ShelfLabel) => (
    <li key={book.id}>
      <ShelfPlank />
      <ShelfTile href={`${shelf}?book=${book.id}`} book={book} label={label} glow={mine(book.id)?.status === "reading"} current={book.id === openId} />
    </li>
  );
  const columns = open ? "lg:grid-cols-4" : undefined;

  return (
    <>
      <div className={cn(open && "hidden lg:block")}>
        <PageHeader
          back={{ href: `/clubs/${club.id}`, label: club.name }}
          title="Club shelf"
          description="What you're reading together, and free books everyone here can open."
          actions={<ButtonLink href={`${shelf}/add`}>Add a free book</ButtonLink>}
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
              <EmptyState title="Nothing here yet" action={<ButtonLink href={`${shelf}/add`} variant="secondary" size="sm">Add a free book</ButtonLink>}>
                Classics with a free ebook or audiobook that everyone in the club can open.
              </EmptyState>
            ) : (
              <CoverShelf look={look} className={columns}>
                {free.map(({ book }) => tile(book, freeBookLabel(book.title, mine(book.id), readersOf(book.id), editionsOf(book))))}
              </CoverShelf>
            )}
          </Section>
          <p className="max-w-prose text-sm text-ink-muted">{SHELF_NOTE}</p>
        </div>
        {open && (
          <aside aria-label={open.book.title} className="flex flex-col gap-4 lg:sticky lg:top-24">
            <Link href={shelf} className="tap-target inline-flex items-center gap-1.5 self-start text-sm font-medium text-ink-muted hover:text-ink lg:hidden">
              <span aria-hidden>←</span> Club shelf
            </Link>
            <ShelfPanel
              club={club}
              viewerId={viewer.id}
              read={read}
              free={freeBook}
              copies={copies}
              closeHref={shelf}
            />
          </aside>
        )}
      </div>
    </>
  );
}

function Section({ id, title, count, children }: { id: string; title: string; count: number; children: React.ReactNode }) {
  return (
    <section aria-labelledby={`club-shelf-${id}`} className="flex flex-col gap-4">
      <div className="flex items-baseline justify-between gap-3">
        <h2 id={`club-shelf-${id}`} className="font-display text-xl font-semibold text-ink">
          {title}
        </h2>
        {count > 0 && <span className="text-sm text-ink-faint">{countLabel(count)}</span>}
      </div>
      {children}
    </section>
  );
}

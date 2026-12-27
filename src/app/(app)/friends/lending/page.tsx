import type { Metadata } from "next";
import Link from "next/link";
import { LendIcon } from "@/components/lending-sections";
import { MorphCover } from "@/components/cover-morph";
import { CoverReflection, ShelfEdgeLabel, ShelfPlank, shelfProps } from "@/components/shelf-look";
import { BookCover, LitBook } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { menuItem } from "@/components/ui/menu";
import { Check, PickOne } from "@/components/ui/menu-icons";
import { PageHeader } from "@/components/ui/page-header";
import { Popover } from "@/components/ui/popover";
import { SectionCard } from "@/components/ui/section-card";
import { YourBooksBackdrop } from "@/components/your-books-backdrop";
import { countLabel } from "@/domain/bookcase";
import { LENDING_COPY, firstName, freeFormats, friendCopyLabel, friendShelves, lendingFriends, type FriendCopy } from "@/domain/lending";
import { labelWords } from "@/domain/shelf-label";
import type { ShelfEdge } from "@/domain/shelf-look";
import { dayKey } from "@/domain/stats";
import { cn } from "@/lib/cn";
import { getFreeToShare, getFriendsLending, getMyLending } from "@/lib/lending";
import { markSeen } from "@/lib/notifications";
import { getMyBookcaseLook } from "@/lib/profile-space";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Friends' lending shelf" };

/** A friend's copy standing on the shelf. One that's out stands back a little; the one with you doesn't. */
function CopyTile({ copy, today, edge }: { copy: FriendCopy; today: string; edge: ShelfEdge | null }) {
  const { book } = copy;
  const label = friendCopyLabel(copy, today);
  return (
    <Link
      href={copy.with_me ? `/books/${book.id}` : `/friends/lending/${copy.user_book_id}`}
      className={cn("group flex flex-col", edge !== "labels" && "gap-2")}
      title={`${book.title}, ${firstName(copy.owner)}'s copy`}
    >
      <span className="shelf-stand relative block">
        <LitBook className={cn("transition-transform duration-200 group-hover:-translate-y-1 group-focus-visible:-translate-y-1", copy.state !== "home" && !copy.with_me && "opacity-(--faded)")}>
          <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
        </LitBook>
        {edge && <CoverReflection title={book.title} src={book.cover_url} />}
        <span aria-hidden className="shelf-shadow absolute inset-x-[8%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />
      </span>
      {edge === "labels" ? <ShelfEdgeLabel label={label} named /> : <span className="truncate text-xs text-ink-muted">{labelWords(label)}</span>}
    </Link>
  );
}

/**
 * What your friends would lend you: their paper books and comics on one bookcase, what's free to
 * ask for first, then what's out. Under it, books out of copyright to send to anyone. The iPhone
 * app's LendingShelfView.
 */
export default async function LendingPage({ searchParams }: PageProps<"/friends/lending">) {
  const params = await searchParams;
  const seen = markSeen({ friends: true });
  const [copies, mine, free, look, timeZone] = await Promise.all([getFriendsLending(), getMyLending(), getFreeToShare(), getMyBookcaseLook(), getViewerTimeZone()]);
  await seen;
  const today = dayKey(new Date(), timeZone);
  const friends = lendingFriends(copies);
  const only = friends.find((f) => f.person.username === params.friend) ?? null;
  const shelves = friendShelves(only ? copies.filter((c) => c.owner.id === only.person.id) : copies);
  const shelved = look.shelf !== "none";
  const edge = shelved ? look.edge : null;
  const choices = [{ key: "all", name: "All friends", count: copies.length, href: "/friends/lending" }, ...friends.map((f) => ({ key: f.person.id, name: f.person.display_name, count: f.count, href: `/friends/lending?friend=${encodeURIComponent(f.person.username)}` }))];
  const now = choices.find((c) => c.key === only?.person.id) ?? choices[0];
  return (
    <>
      <YourBooksBackdrop books={shelves.flatMap((s) => s.copies.map((c) => c.book))} />
      <PageHeader
        back={{ href: "/friends", label: "Friends" }}
        title="Friends' lending shelf"
        actions={
          friends.length > 1 && (
            <Popover
              align="left"
              menu
              ariaLabel={`${now.name} ${now.count}, choose a friend`}
              panelClassName="w-[min(18rem,calc(100vw-1rem))]"
              buttonClassName="tap-target glass flex h-10 max-w-full items-center gap-2 rounded-full border border-line-strong px-3.5 font-semibold text-ink transition-colors hover:border-ink-faint"
              label={
                <>
                  <span className="min-w-0 truncate">{now.name}</span>
                  <span className="font-normal text-ink-faint">{now.count}</span>
                  <PickOne />
                </>
              }
            >
              {choices.map((c) => (
                <Link key={c.key} role="menuitemradio" aria-checked={c === now} href={c.href} className={menuItem}>
                  <span className="flex min-w-0 items-baseline gap-2">
                    <span className="truncate">{c.name}</span>
                    <span className="text-ink-faint">{c.count}</span>
                  </span>
                  {c === now && <Check />}
                </Link>
              ))}
            </Popover>
          )
        }
      />
      <div className="flex flex-col gap-8">
        {shelves.length === 0 && (
          <EmptyState title={LENDING_COPY.emptyTitle} action={<ButtonLink href="/shelf" variant="secondary">Open your Library</ButtonLink>}>
            {LENDING_COPY.empty}
          </EmptyState>
        )}
        {shelves.map((shelf) => (
          <section key={shelf.key} aria-labelledby={`lending-${shelf.key}`} className="flex flex-col gap-4">
            <header className="flex items-baseline justify-between gap-3 border-b border-line pb-2">
              <h2 id={`lending-${shelf.key}`} className="font-display text-2xl font-semibold tracking-tight">
                {shelf.title}
              </h2>
              <span className="text-sm text-ink-faint">{countLabel(shelf.copies.length)}</span>
            </header>
            <ul className={cn("cover-shelf grid grid-cols-3 gap-x-4 gap-y-7 sm:grid-cols-4 md:grid-cols-5 lg:grid-cols-6", shelved && "shelved")} {...shelfProps(look)}>
              {shelf.copies.map((copy) => (
                <li key={copy.user_book_id}>
                  {shelved && <ShelfPlank />}
                  <CopyTile copy={copy} today={today} edge={edge} />
                </li>
              ))}
            </ul>
          </section>
        ))}
        {mine.length > 0 && (
          <Link href="/shelf?shelf=lending" className="inline-flex min-h-11 items-center gap-2 self-start text-sm font-medium text-ink-muted transition-colors hover:text-ink">
            <LendIcon />
            {countLabel(mine.length)} of yours on your own lending shelf
          </Link>
        )}
        {free.length > 0 && (
          <SectionCard id="free" title="Free to share">
            <p className="max-w-prose text-sm text-ink-muted">{LENDING_COPY.free}</p>
            <ul className="grid grid-cols-1 gap-x-8 divide-y divide-line sm:grid-cols-2 sm:divide-y-0 xl:grid-cols-3">
              {free.map((b) => (
                <li key={b.id} className="flex items-center gap-3 py-3">
                  <Link href={`/books/${b.id}`} className="group flex min-w-0 flex-1 items-center gap-3">
                    <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-11" />
                    <span className="flex min-w-0 flex-col">
                      <span className="line-clamp-2 text-sm font-semibold text-ink group-hover:text-accent">{b.title}</span>
                      {b.authors[0] && <span className="truncate text-xs text-ink-muted">{b.authors[0]}</span>}
                      <span className="text-xs text-ink-faint">{freeFormats(b)}</span>
                    </span>
                  </Link>
                  <ButtonLink href={`/books/${b.id}/share?to=recommend`} size="sm" variant="secondary" aria-label={`Send ${b.title} to a friend`}>
                    Send
                  </ButtonLink>
                </li>
              ))}
            </ul>
          </SectionCard>
        )}
      </div>
    </>
  );
}

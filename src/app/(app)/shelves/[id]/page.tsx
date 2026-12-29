import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { CheerButtons } from "@/components/cheer-buttons";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { ReplyIcon } from "@/components/reply-thread";
import { AddShelfBook, OwnShelfBooks, RenameShelfLink, ShelfActions, ShelfMoreMenu, ShelfReplies, ShelfSharing, ShelfSuggestions } from "@/components/shared-shelf";
import { ShelfBookRow } from "@/components/shelf-book-row";
import { Avatar } from "@/components/ui/avatar";
import { BackLink } from "@/components/ui/back-link";
import { ButtonLink } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { ProgressBar } from "@/components/ui/progress";
import { SectionCard } from "@/components/ui/section-card";
import { displayText } from "@/domain/moderation";
import { replyLabel } from "@/domain/reviews";
import { SHELF_BOOKS_SHOWN, copiedFromText, shelfFacts, shelfPath, shelfProgressText, type SharedShelf } from "@/domain/shelves";
import { counted, firstName, possessive } from "@/domain/words";
import { getFriendsOverview, getMyProfile, getMySettings } from "@/lib/data";
import { getShelfPage } from "@/lib/shelves";
import { getViewer } from "@/lib/supabase/server";

export async function generateMetadata({ params }: PageProps<"/shelves/[id]">): Promise<Metadata> {
  const shelf = await getShelfPage((await params).id);
  return { title: shelf?.name ?? "Shelf" };
}

/**
 * One shelf on its own page, for whoever may open it: its owner (who sets who can see it,
 * numbers it, writes a note on each book and shares it), the people who can see the owner's
 * library (who cheer, answer, add its books, save a copy and suggest one), and someone signed
 * in who only has its link. Without an account the same address shows src/app/shelf-card.
 */
export default async function ShelfPage({ params }: PageProps<"/shelves/[id]">) {
  const { id } = await params;
  const [shelf, viewer, me] = await Promise.all([getShelfPage(id), getViewer(), getMyProfile()]);
  if (!shelf || !viewer) notFound();
  const filterProfanity = me?.filter_profanity ?? true;
  return (
    <>
      {shelf.books[0] && <CoverBackdrop book={shelf.books[0].book} />}
      {shelf.viewer === "owner" ? <OwnShelf shelf={shelf} viewerId={viewer.id} filterProfanity={filterProfanity} /> : <TheirShelf shelf={shelf} viewerId={viewer.id} filterProfanity={filterProfanity} />}
    </>
  );
}

const columns = "flex flex-col gap-5 lg:flex-row lg:items-start lg:gap-8";
const side = "flex min-w-0 flex-col gap-4 lg:sticky lg:top-28 lg:w-[23.5rem] lg:shrink-0";

/** Where a copy came from, with a way back to it while it can still be opened. */
function CopiedFrom({ from }: { from: NonNullable<SharedShelf["copied_from"]> }) {
  const text = copiedFromText(from);
  return (
    <p className="text-sm text-ink-muted">
      {from.shelf ? (
        <Link href={shelfPath(from.shelf.id)} className="underline underline-offset-2 hover:text-ink">
          {text}
        </Link>
      ) : (
        text
      )}
    </p>
  );
}

async function OwnShelf({ shelf, viewerId, filterProfanity }: { shelf: SharedShelf; viewerId: string; filterProfanity: boolean }) {
  const [settings, overview] = await Promise.all([getMySettings(), getFriendsOverview()]);
  const friends = overview.friends.map(({ id, username, display_name, avatar_url }) => ({ id, username, display_name, avatar_url }));
  return (
    <div className="flex flex-col gap-5">
      <BackLink href={`/shelf?shelf=${shelf.id}`} label="Library" />
      <header className="flex flex-col gap-1">
        <h1 className="font-display text-3xl leading-tight font-semibold tracking-tight break-words text-ink">{shelf.name}</h1>
        <p className="text-sm text-ink-muted">
          Your shelf · {counted(shelf.count, "book")} · <RenameShelfLink shelf={shelf} />
        </p>
        {shelf.description && <p className="max-w-prose text-ink-muted">{displayText(shelf.description, false)}</p>}
        {shelf.copied_from && <CopiedFrom from={shelf.copied_from} />}
      </header>
      <div className={columns}>
        <div className={side}>
          <ShelfSharing shelf={shelf} librarySetting={settings.shelf_visibility} friends={friends} />
          <ShelfSuggestions shelf={shelf} filterProfanity={filterProfanity} />
          {(shelf.shared_at || shelf.reply_count > 0 || shelf.cheers.length > 0) && (
            <>
              {shelf.cheers.length > 0 && (
                <Card className="flex flex-wrap items-center gap-3 p-card">
                  <span className="text-sm text-ink-muted">Cheers from friends</span>
                  <CheerButtons shelfId={shelf.id} cheers={shelf.cheers} viewerId={viewerId} readOnly />
                </Card>
              )}
              <ShelfReplies shelf={shelf} viewerId={viewerId} filterProfanity={filterProfanity} />
            </>
          )}
        </div>
        <div className="min-w-0 flex-1">
          <OwnShelfBooks
            shelf={shelf}
            filterProfanity={filterProfanity}
            add={
              <ButtonLink href={`/shelf?shelf=${shelf.id}`} size="sm" variant="secondary">
                Add books in your Library
              </ButtonLink>
            }
          />
        </div>
      </div>
    </div>
  );
}

function TheirShelf({ shelf, viewerId, filterProfanity }: { shelf: SharedShelf; viewerId: string; filterProfanity: boolean }) {
  const first = firstName(shelf.owner.display_name);
  const progress = shelfProgressText(shelf);
  // Somebody who only has the link reads the shelf; the cheers and the thread are for the owner's people.
  const social = shelf.viewer === "friend";
  const shown = shelf.books.slice(0, SHELF_BOOKS_SHOWN);
  const more = shelf.books.slice(SHELF_BOOKS_SHOWN);
  const row = (entry: SharedShelf["books"][number], i: number) => (
    <li key={entry.book.id} className="flex items-start gap-3 py-3">
      <ShelfBookRow entry={entry} number={shelf.numbered ? i + 1 : undefined} filterProfanity={filterProfanity} trailing={<AddShelfBook entry={entry} />} />
    </li>
  );
  return (
    <div className="flex flex-col gap-5">
      <BackLink href={`/people/${shelf.owner.username}`} label={first} />
      <div className={columns}>
        <div className={side}>
          <Card className="flex flex-col gap-3 p-card">
            <div className="flex flex-wrap items-start justify-between gap-2">
              <h1 className="min-w-0 flex-1 font-display text-3xl leading-tight font-semibold tracking-tight break-words text-ink">{shelf.name}</h1>
              <ShelfMoreMenu shelf={shelf} />
            </div>
            <p className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-ink-muted">
              <Link href={`/people/${shelf.owner.username}`} className="inline-flex items-center gap-2 font-semibold text-ink hover:text-accent">
                <Avatar name={shelf.owner.display_name} src={shelf.owner.avatar_url} size="sm" className="size-6 text-[0.625rem]" />
                {first}
              </Link>
              <span>· {shelfFacts(shelf)}</span>
            </p>
            {shelf.description && <p className="text-ink-muted">{displayText(shelf.description, filterProfanity)}</p>}
            {shelf.copied_from && <CopiedFrom from={shelf.copied_from} />}
            {progress && (
              <div className="flex flex-col gap-1.5">
                <p className="text-sm font-semibold text-ink">{progress}</p>
                <ProgressBar value={shelf.count > 0 ? ((shelf.my_read ?? 0) / shelf.count) * 100 : 0} label={progress} className="h-1.5" />
              </div>
            )}
            {social && (
              <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
                <CheerButtons shelfId={shelf.id} cheers={shelf.cheers} viewerId={viewerId} />
                <a href="#replies" className="inline-flex items-center gap-1.5 text-sm font-medium text-accent hover:underline">
                  <ReplyIcon />
                  {replyLabel(shelf.reply_count)}
                </a>
              </div>
            )}
            <ShelfActions shelf={shelf} />
          </Card>
          {social && <ShelfReplies shelf={shelf} viewerId={viewerId} filterProfanity={filterProfanity} />}
        </div>
        <div className="min-w-0 flex-1">
          <SectionCard id="books" title="The books" aside={<span className="text-xs text-ink-faint">{possessive(first)} order</span>}>
            {shelf.books.length === 0 ? (
              <p className="text-sm text-ink-muted">No books on this shelf yet.</p>
            ) : (
              <>
                <ol className="-my-3 flex flex-col divide-y divide-line">{shown.map(row)}</ol>
                {more.length > 0 && (
                  <details className="group border-t border-line pt-3">
                    <summary className="flex cursor-pointer list-none items-center justify-center gap-1 text-sm font-medium text-accent hover:underline [&::-webkit-details-marker]:hidden">
                      <span className="group-open:hidden">Show all {shelf.books.length}</span>
                      <span className="hidden group-open:inline">Show fewer</span>
                    </summary>
                    <ol start={SHELF_BOOKS_SHOWN + 1} className="flex flex-col divide-y divide-line pt-1">
                      {more.map((entry, i) => row(entry, SHELF_BOOKS_SHOWN + i))}
                    </ol>
                  </details>
                )}
              </>
            )}
          </SectionCard>
        </div>
      </div>
    </div>
  );
}

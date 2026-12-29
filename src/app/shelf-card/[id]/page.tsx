import type { Metadata } from "next";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { JoinBookWorms } from "@/components/make-your-own";
import { ShelfBookRow } from "@/components/shelf-book-row";
import { ButtonLink } from "@/components/ui/button";
import { SectionCard } from "@/components/ui/section-card";
import { inviteDevice } from "@/domain/invites";
import { displayText } from "@/domain/moderation";
import { SHELF_BOOKS_SHOWN, shelfFacts, shelfPath, type SharedShelf } from "@/domain/shelves";
import { appStoreBanner } from "@/domain/site";
import { firstName } from "@/domain/words";
import { SITE_OPEN_GRAPH } from "@/lib/link-preview";
import { getShelfPage } from "@/lib/shelves";
import { getViewer } from "@/lib/supabase/server";

/**
 * What someone without an account sees at /shelves/<id> (src/proxy.ts sends them here; the
 * address bar keeps the shelf's own address). Only a shelf its owner set to "Anyone with the
 * link" opens: its name, whose it is, the books in order and the owner's notes. No ratings,
 * dates, cheers or replies, and never a book the owner keeps private (shelf_page()).
 */

export async function generateMetadata({ params }: PageProps<"/shelf-card/[id]">): Promise<Metadata> {
  const shelf = await getShelfPage((await params).id);
  // Meant for the people it's sent to, not for search results.
  const robots = { index: false, follow: false };
  if (!shelf) return { title: "Shared shelf", robots };
  const title = `${shelf.name}, a shelf by ${firstName(shelf.owner.display_name)}`;
  const description = shelf.description || "Join Book Worms to keep a shelf of your own, tick these off, and see what your friends think.";
  return {
    title: { absolute: `${title} · Book Worms` },
    description,
    robots,
    alternates: { canonical: shelfPath(shelf.id) },
    // With the app installed, Safari's banner opens the shelf in it.
    itunes: appStoreBanner(shelfPath(shelf.id)),
    openGraph: { ...SITE_OPEN_GRAPH, title, description, url: shelfPath(shelf.id) },
    twitter: { card: "summary", title, description },
  };
}

export default async function SharedShelfPage({ params }: PageProps<"/shelf-card/[id]">) {
  const { id } = await params;
  const [viewer, shelf, headerList] = await Promise.all([getViewer(), getShelfPage(id), headers()]);
  // Signed in, the shelf's full page is the better one (it says so itself when it can't be opened).
  if (viewer) redirect(shelfPath(id));
  const next = shelf ? shelfPath(shelf.id) : undefined;

  return (
    <div className="mx-auto flex min-h-dvh max-w-2xl flex-col gap-8 px-5 py-6">
      {shelf?.books[0] && <CoverBackdrop book={shelf.books[0].book} />}
      <header className="flex items-center justify-between gap-4">
        <Wordmark />
        <ButtonLink href={next ? `/sign-in?next=${encodeURIComponent(next)}` : "/sign-in"} variant="secondary" size="sm">
          Sign in
        </ButtonLink>
      </header>
      <main id="main" tabIndex={-1} className="flex flex-1 flex-col gap-6 pb-10">
        {shelf ? (
          <>
            <section aria-labelledby="shared-shelf" className="flex flex-col gap-2">
              <h1 id="shared-shelf" className="font-display text-3xl font-semibold tracking-tight text-balance break-words sm:text-4xl">
                {shelf.name}
              </h1>
              <p className="text-ink-muted">
                A shelf by {firstName(shelf.owner.display_name)} · {shelfFacts(shelf)}
              </p>
              {shelf.description && <p className="max-w-prose text-ink-muted">{displayText(shelf.description, true)}</p>}
            </section>
            <Books shelf={shelf} />
          </>
        ) : (
          <div className="flex flex-1 flex-col justify-center gap-1.5">
            <h1 className="font-display text-3xl font-semibold tracking-tight">This shelf isn&apos;t open to everyone</h1>
            <p className="text-ink-muted">Its owner may have kept it for friends, or taken it down. If you know them on Book Worms, sign in to see it.</p>
          </div>
        )}
        <JoinBookWorms device={inviteDevice(headerList.get("user-agent"))} title={shelf ? "Keep a shelf of your own" : "Join Book Worms"} next={next} appFirst>
          {shelf ? "Track what you read, tick these off, and see what your friends think. It's free." : "Keep track of what you read in print, ebook or audiobook, and read along with friends. It's free."}
        </JoinBookWorms>
        {shelf && <p className="text-xs text-ink-faint">Only shelves set to Anyone with the link open here. No ratings, dates, cheers or replies, and never a private book.</p>}
      </main>
    </div>
  );
}

function Books({ shelf }: { shelf: SharedShelf }) {
  if (shelf.books.length === 0) {
    return (
      <SectionCard title="The books">
        <p className="text-sm text-ink-muted">No books on this shelf yet.</p>
      </SectionCard>
    );
  }
  const row = (entry: SharedShelf["books"][number], i: number) => (
    <li key={entry.book.id} className="flex items-start gap-3 py-3">
      <ShelfBookRow entry={entry} number={shelf.numbered ? i + 1 : undefined} linked={false} />
    </li>
  );
  const more = shelf.books.slice(SHELF_BOOKS_SHOWN);
  return (
    <SectionCard title="The books">
      <ol className="-my-3 flex flex-col divide-y divide-line">{shelf.books.slice(0, SHELF_BOOKS_SHOWN).map(row)}</ol>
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
    </SectionCard>
  );
}

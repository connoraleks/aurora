import type { Metadata } from "next";
import { cookies } from "next/headers";
import Link from "next/link";
import { AddToShelfButton, type ShelfPick } from "@/components/add-to-shelf";
import { Bookcase } from "@/components/bookcase";
import { AddBookButton, LibraryTabs } from "@/components/library-tabs";
import { CurrentReadsBackdrop } from "@/components/your-books-backdrop";
import { Alert } from "@/components/ui/alert";
import { AskFirstButton } from "@/components/ui/ask-first";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { ARRANGE_COOKIE, arrangementFromSort, parseArrangement } from "@/domain/arrangement";
import { COLLAPSED_COOKIE, filterEntries, parseCollapsed, offersKindFilter, parseKind, parseSort, parseStatus, parseView, stackYears } from "@/domain/bookcase";
import { filterByTag, parseTagParam } from "@/domain/book-tags";
import { loanShelves } from "@/domain/lending";
import { dayKey } from "@/domain/stats";
import { loadMyTags } from "@/lib/book-tags";
import { getMyCollections, getMySeriesGaps, getMyShelf, getMyStacks } from "@/lib/data";
import { scheduleCoverRefresh } from "@/lib/covers";
import { getMyBorrowing, getMyLending } from "@/lib/lending";
import { getMyBookcaseLook } from "@/lib/profile-space";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { bookcasePalettes } from "@/lib/spine-colors";
import { deleteStackAction, renameStackAction } from "./actions";

// Room for the cover check that runs after the page is sent (see scheduleCoverRefresh).
export const maxDuration = 60;

export const metadata: Metadata = { title: "Library" };

export default async function ShelfPage({ searchParams }: PageProps<"/shelf">) {
  const params = await searchParams;
  const shelfId = typeof params.shelf === "string" ? params.shelf : null;
  const stackParam = typeof params.stack === "string" ? params.stack : null;
  const seriesParam = typeof params.series === "string" ? params.series.slice(0, 200) : null;
  const sort = parseSort(params.sort, true);
  const view = parseView(params.view);
  const query = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status = parseStatus(params.status);
  const kind = parseKind(params.type);

  // These three are local (session check, cookie), so nothing below waits on the network for them.
  const [viewer, supabase, timeZone, cookieStore] = await Promise.all([getViewer(), createClient(), getViewerTimeZone(), cookies()]);
  // Sections folded shut on this device (SectionFold keeps the cookie).
  const collapsed = parseCollapsed(cookieStore.get(COLLAPSED_COOKIE)?.value);
  // How the whole Library is arranged on this device (View keeps the cookie). An old
  // link's ?sort= still shows what that sort did.
  const arrangement =
    typeof params.sort === "string" && !shelfId ? arrangementFromSort(sort) : parseArrangement(cookieStore.get(ARRANGE_COOKIE)?.value);
  // One round of requests for the whole page; only the series gaps need the shelf first.
  const shelfLoad = getMyShelf();
  const [shelf, collections, stacks, stats, toCheck, gaps, shelfLook, myTags, palettes, lending, borrowing] = await Promise.all([
    shelfLoad,
    getMyCollections(),
    getMyStacks(),
    viewer ? loadReadingStats(supabase, viewer.id, timeZone) : null,
    viewer
      ? supabase
          .from("user_books")
          .select("id", { count: "exact", head: true })
          .eq("user_id", viewer.id)
          .eq("needs_check", true)
          .then((res) => res.count ?? 0)
      : 0,
    // "+ Add" slots for books of your series you don't have yet.
    !shelfId && (arrangement.by === "series" || seriesParam) ? shelfLoad.then(getMySeriesGaps) : undefined,
    // The boards and keepsakes your bookcase stands on, here as on your profile.
    getMyBookcaseLook(),
    // Your own tags, for the tag row (none while the table isn't deployed yet).
    loadMyTags(supabase),
    // The Spines view draws each book in its cover's colors.
    view === "spines" ? shelfLoad.then((entries) => bookcasePalettes(supabase, entries.map((e) => e.book.cover_url))) : undefined,
    // The books you lend and the ones you've borrowed: two more shelves in the shelf menu.
    getMyLending(),
    getMyBorrowing(),
  ]);
  const tag = parseTagParam(params.tag, myTags.all);
  const openStack = stackParam && stacks[stackParam] != null ? { id: stackParam, name: stacks[stackParam] } : null;
  // "2024–26" when the open stack's books were read over more than one year.
  const openStackYears = openStack ? stackYears(shelf.filter((e) => e.stack_id === openStack.id)) : null;
  await scheduleCoverRefresh(supabase, viewer?.id);
  const selected = shelfId ? (collections.find((c) => c.id === shelfId) ?? null) : null;
  const loans = loanShelves(lending, borrowing, shelf, dayKey(new Date(), timeZone));
  const openShelf = selected?.id ?? loans.find((l) => l.id === shelfId)?.id ?? null;
  // With one of your shelves open, adding is about that shelf.
  const picks: ShelfPick[] = selected
    ? shelf.map((e) => ({ id: e.id, status: e.status, book: { title: e.book.title, authors: e.book.authors, series_name: e.series_name ?? e.book.series_name, cover: e.book.cover_url } }))
    : [];
  const addButton = <ButtonLink href="/search?type=books">Add a book</ButtonLink>;
  // Importing (Goodreads, StoryGraph, Hardcover, Audible) is a one-time job: it's on an empty Library, in Settings, and Search finds it.
  const importButton = (
    <ButtonLink href="/shelf/import" variant="secondary">
      Import your books
    </ButtonLink>
  );

  return (
    <>
      <CurrentReadsBackdrop />
      {/* The tab bar says Library and the shelf's name says which books, so the page's title is for screen readers. */}
      <h1 className="sr-only">Your books</h1>
      {!!toCheck && (
        <Alert tone="info" className="mb-6">
          {toCheck === 1 ? "One imported book needs" : `${toCheck} imported books need`} a quick check: we matched{" "}
          {toCheck === 1 ? "it" : "them"} by title.{" "}
          <Link href="/shelf/import#check" className="font-medium underline">
            Check now
          </Link>
        </Alert>
      )}
      {shelf.length === 0 ? (
        <>
          <div className="mb-6">
            <LibraryTabs active="books" flush />
          </div>
          <EmptyState
            title="Your library is empty"
            action={
              <div className="flex flex-wrap justify-center gap-2">
                {addButton}
                {importButton}
              </div>
            }
          >
            {/* Same words as the iPhone's empty Library (ShelfView emptyState), which adds a line on files it can open. */}
            Add what you&apos;re reading now, or bring in your history from Goodreads, StoryGraph, Hardcover or Audible. Kindle, library and paper books
            all count too; you log progress by hand.
          </EmptyState>
        </>
      ) : (
        <div className="flex flex-col gap-8">
          <Bookcase
            entries={filterByTag(filterEntries(shelf, { query, status, kind }), myTags, tag)}
            search={{ query, status, total: shelf.length, tag, tags: myTags.all }}
            kind={kind}
            offerKinds={offersKindFilter(shelf, kind)}
            collections={collections}
            base="/shelf"
            view={view}
            sort={sort}
            shelfId={openShelf}
            loans={loans}
            lends={{ lending, borrowing }}
            estimates={stats?.estimates}
            today={stats?.today}
            lead={<LibraryTabs active="books" flush />}
            action={selected ? <AddToShelfButton key={selected.id} shelf={selected} library={picks} /> : <AddBookButton />}
            menus
            missing={gaps}
            stacks={stacks}
            stackId={openStack?.id ?? null}
            arrangement={arrangement}
            seriesKey={seriesParam}
            collapsed={collapsed}
            shelfLook={shelfLook}
            palettes={palettes}
          />
          {seriesParam && !openStack && !openShelf && (
            <p className="text-sm text-ink-muted">
              Every book of this series in your library, in reading order. Books you add later join the stack by themselves.
            </p>
          )}
          {openStack && (
            <Card>
              <CardHeader>
                <CardTitle>Stack “{openStack.name}”</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-4">
                <p className="text-sm text-ink-muted">
                  Drag a cover onto another to rearrange the stack, or down to “Take out of the stack” to take it out (right-click it
                  or tap ⋯ for the same). <Link href="/shelf" className="font-medium text-ink underline underline-offset-2">Back to your library</Link>
                </p>
                {openStackYears && (
                  <p className="text-sm text-ink-muted">
                    You read these over {openStackYears}. The stack sits with the year of your latest finish, and every book still counts
                    in the year you read it.
                  </p>
                )}
                <form id="stack-name" action={renameStackAction} className="flex scroll-mt-24 flex-wrap items-end gap-2">
                  <input type="hidden" name="stackId" value={openStack.id} />
                  <label className="flex flex-col gap-1 text-sm">
                    <span className="text-ink-muted">Name</span>
                    <input
                      key={openStack.name}
                      name="name"
                      defaultValue={openStack.name}
                      maxLength={60}
                      placeholder="Named after its series or author"
                      className="h-10 rounded-xl border border-line bg-transparent px-3 text-base text-ink"
                    />
                  </label>
                  <Button type="submit" size="sm" variant="secondary">
                    Rename
                  </Button>
                  <p className="basis-full text-xs text-ink-muted">Clear the name to name the stack after its series (or author) again.</p>
                </form>
                {/* Asks first, as the stack's own menu in the Library and the iPhone app do. */}
                <div className="flex flex-wrap border-t border-line pt-4">
                  <AskFirstButton
                    label="Unstack all"
                    edge="start"
                    question={`Unstack “${openStack.name}”?`}
                    detail="Every book stays in your library."
                    confirmLabel="Unstack all"
                    danger
                    action={deleteStackAction}
                    fields={{ stackId: openStack.id }}
                  />
                </div>
              </CardBody>
            </Card>
          )}
        </div>
      )}
    </>
  );
}

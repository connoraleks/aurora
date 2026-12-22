import type { Metadata } from "next";
import { cookies } from "next/headers";
import Link from "next/link";
import { Bookcase } from "@/components/bookcase";
import { LibraryTabs } from "@/components/library-tabs";
import { Alert } from "@/components/ui/alert";
import { NewShelfForm } from "@/components/shelf-forms";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { ARRANGE_COOKIE, arrangementFromSort, parseArrangement } from "@/domain/arrangement";
import { COLLAPSED_COOKIE, countLabel, filterEntries, parseCollapsed, offersKindFilter, parseKind, parseSort, parseStatus, parseView, stackYears } from "@/domain/bookcase";
import { filterByTag, parseTagParam } from "@/domain/book-tags";
import { loadMyTags } from "@/lib/book-tags";
import { getMyCollections, getMySeriesGaps, getMyShelf, getMyStacks } from "@/lib/data";
import { scheduleCoverRefresh } from "@/lib/covers";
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
  const [shelf, collections, stacks, stats, toCheck, gaps, shelfLook, myTags, palettes] = await Promise.all([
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
  ]);
  const tag = parseTagParam(params.tag, myTags.all);
  const openStack = stackParam && stacks[stackParam] != null ? { id: stackParam, name: stacks[stackParam] } : null;
  // "2024–26" when the open stack's books were read over more than one year.
  const openStackYears = openStack ? stackYears(shelf.filter((e) => e.stack_id === openStack.id)) : null;
  await scheduleCoverRefresh(supabase, viewer?.id);
  const selected = shelfId ? (collections.find((c) => c.id === shelfId) ?? null) : null;
  const read = shelf.filter((e) => e.status === "finished").length;
  const addButton = <ButtonLink href="/search?type=books">Add a book</ButtonLink>;
  const importButton = (
    <ButtonLink href="/shelf/import" variant="secondary">
      Import your books
    </ButtonLink>
  );

  const lead = (
    <>
      <LibraryTabs active="books" flush />
      {/* On a phone the All books pill has the total. */}
      {shelf.length > 0 && (
        <p className="text-sm whitespace-nowrap text-ink-muted max-lg:hidden">
          {countLabel(shelf.length)}, {read} read
        </p>
      )}
    </>
  );
  // Importing (Goodreads, StoryGraph, Hardcover, Audible) is a one-time job: it's on an empty Library, in Settings, and Search finds it.
  const add = (
    <ButtonLink href="/search?type=books" size="sm" className="lg:h-9">
      {/* The narrowest phones keep it on the tabs' row. */}
      <span>
        Add<span className="max-[359px]:sr-only"> a book</span>
      </span>
    </ButtonLink>
  );

  return (
    <>
      {/* The tab bar says Library and the pills say which books, so the page's title is for screen readers. */}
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
            shelfId={selected?.id ?? null}
            estimates={stats?.estimates}
            today={stats?.today}
            toolbarExtra={<NewShelfForm />}
            lead={lead}
            action={add}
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
          {seriesParam && !openStack && !selected && (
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
                  Drag a cover onto another to rearrange the stack. To take a book out, right-click it (or tap ⋯) and choose
                  Take out of stack. <Link href="/shelf" className="font-medium text-ink underline underline-offset-2">Back to your library</Link>
                </p>
                {openStackYears && (
                  <p className="text-sm text-ink-muted">
                    You read these over {openStackYears}. The stack sits with the year of your latest finish, and every book still counts
                    in the year you read it.
                  </p>
                )}
                <form action={renameStackAction} className="flex flex-wrap items-end gap-2">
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
                <form action={deleteStackAction} className="border-t border-line pt-4">
                  <input type="hidden" name="stackId" value={openStack.id} />
                  <p className="mb-2 text-sm text-ink-muted">Unstacking keeps every book in your library.</p>
                  <Button type="submit" size="sm" variant="ghost">
                    Unstack all
                  </Button>
                </form>
              </CardBody>
            </Card>
          )}
        </div>
      )}
    </>
  );
}

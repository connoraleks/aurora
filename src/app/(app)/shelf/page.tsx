import type { Metadata } from "next";
import { Bookcase } from "@/components/bookcase";
import { LibraryTabs } from "@/components/library-tabs";
import { NewShelfForm, RenameShelfForm } from "@/components/shelf-forms";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { countLabel, parseSort, parseView } from "@/domain/bookcase";
import { getMyCollections, getMyProfile, getMySettings, getMyShelf } from "@/lib/data";
import { scheduleCoverRefresh } from "@/lib/covers";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { deleteShelfAction } from "./actions";

export const metadata: Metadata = { title: "Library" };

const VISIBILITY_NOTE: Record<string, string> = {
  everyone: "Anyone on Book Worms can see your library.",
  friends_and_clubs: "Your friends and clubmates can see your library.",
  friends: "Your friends can see your library.",
  only_me: "Only you can see your library.",
};

export default async function ShelfPage({ searchParams }: PageProps<"/shelf">) {
  const params = await searchParams;
  const sort = parseSort(params.sort);
  const view = parseView(params.view);
  const shelfId = typeof params.shelf === "string" ? params.shelf : null;

  const [shelf, collections, me, settings, viewer, supabase, timeZone] = await Promise.all([
    getMyShelf(),
    getMyCollections(),
    getMyProfile(),
    getMySettings(),
    getViewer(),
    createClient(),
    getViewerTimeZone(),
  ]);
  const stats = viewer ? await loadReadingStats(supabase, viewer.id, timeZone) : null;
  await scheduleCoverRefresh(supabase, viewer?.id);
  const selected = shelfId ? (collections.find((c) => c.id === shelfId) ?? null) : null;
  const read = shelf.filter((e) => e.status === "finished").length;
  const addButton = <ButtonLink href="/books/add">Add a book</ButtonLink>;

  return (
    <>
      <LibraryTabs active="books" />
      <PageHeader
        eyebrow="Library"
        title="Your books"
        description={
          shelf.length === 0
            ? "Log progress however you read: pages on paper, percent on an e-reader, or time in an audiobook."
            : `${countLabel(shelf.length)}, ${read} read. ${VISIBILITY_NOTE[settings.shelf_visibility] ?? ""}`
        }
        actions={
          <>
            {me && shelf.length > 0 && (
              <ButtonLink href={`/people/${me.username}`} variant="secondary">
                See it as friends do
              </ButtonLink>
            )}
            {addButton}
          </>
        }
      />
      {shelf.length === 0 ? (
        <EmptyState title="Your library is empty" action={addButton}>
          Add what you&apos;re reading now. Kindle, Audible and library books all count; you just log progress by hand.
        </EmptyState>
      ) : (
        <div className="flex flex-col gap-8">
          <Bookcase
            entries={shelf}
            collections={collections}
            base="/shelf"
            view={view}
            sort={sort}
            shelfId={selected?.id ?? null}
            estimates={stats?.estimates}
            today={stats?.today}
            toolbarExtra={<NewShelfForm />}
          />
          {selected && (
            <Card>
              <CardHeader>
                <CardTitle>Edit “{selected.name}”</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-4">
                <RenameShelfForm key={selected.id} shelfId={selected.id} name={selected.name} description={selected.description} />
                <form action={deleteShelfAction} className="border-t border-line pt-4">
                  <input type="hidden" name="shelfId" value={selected.id} />
                  <p className="mb-2 text-sm text-ink-muted">Deleting a shelf keeps its books in your library.</p>
                  <Button type="submit" size="sm" variant="ghost" className="text-danger">
                    Delete this shelf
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

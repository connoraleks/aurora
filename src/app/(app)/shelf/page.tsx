import type { Metadata } from "next";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ShelfItem } from "@/components/shelf-item";
import { getMyShelf, type ShelfStatus } from "@/lib/data";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Shelf" };

const SECTIONS: { status: ShelfStatus; title: string }[] = [
  { status: "reading", title: "Reading" },
  { status: "want_to_read", title: "Want to read" },
  { status: "finished", title: "Finished" },
  { status: "did_not_finish", title: "Did not finish" },
];

export default async function ShelfPage() {
  const [shelf, viewer, supabase, timeZone] = await Promise.all([getMyShelf(), getViewer(), createClient(), getViewerTimeZone()]);
  const stats = viewer ? await loadReadingStats(supabase, viewer.id, timeZone) : null;
  const addButton = <ButtonLink href="/books/add">Add a book</ButtonLink>;

  return (
    <>
      <PageHeader
        eyebrow="Shelf"
        title="Your books"
        description="Log progress however you read: pages on paper, percent on an e-reader, or time in an audiobook."
        actions={addButton}
      />
      {shelf.length === 0 ? (
        <EmptyState title="Your shelf is empty" action={addButton}>
          Add what you&apos;re reading now. Kindle, Audible and library books all count; you just log progress by hand.
        </EmptyState>
      ) : (
        <div className="flex flex-col gap-6">
          {SECTIONS.map(({ status, title }) => {
            const items = shelf.filter((e) => e.status === status);
            if (items.length === 0) return null;
            return (
              <Card key={status}>
                <CardHeader>
                  <CardTitle>{title}</CardTitle>
                  <span className="text-sm text-ink-faint">{items.length}</span>
                </CardHeader>
                <CardBody className="pt-2">
                  <ul className="flex flex-col divide-y divide-line">
                    {items.map((entry) => (
                      <li key={entry.id}>
                        <ShelfItem entry={entry} estimate={stats?.estimates[entry.id]} today={stats?.today} />
                      </li>
                    ))}
                  </ul>
                </CardBody>
              </Card>
            );
          })}
        </div>
      )}
    </>
  );
}

import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ShelfItem } from "@/components/shelf-item";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { counted } from "@/domain/words";
import { getOpenBooks } from "@/lib/data";
import { personPlace } from "../person-place";

export const metadata: Metadata = { title: "Reading now" };

/** The books a reader has open now, behind the "reading now" number on their profile. */
export default async function ReadingNowPage({ params }: { params: Promise<{ username: string }> }) {
  const place = await personPlace((await params).username);
  if (!place) return null;
  const books = await getOpenBooks(place.readerId);
  // Not somebody whose library you can see: there is no such page.
  if (!books) notFound();
  return (
    <>
      <PageHeader back={place.back} title="Reading now" description={books.length > 0 ? counted(books.length, "book") : undefined} />
      {books.length === 0 ? (
        <EmptyState
          title="Nothing open right now"
          action={
            place.whose.mine && (
              <ButtonLink href="/shelf" size="sm">
                Go to your library
              </ButtonLink>
            )
          }
        >
          {place.whose.mine ? "Start a book and it shows here." : `${place.whose.name} isn't reading anything at the moment.`}
        </EmptyState>
      ) : (
        <Card>
          <CardBody>
            <ul className="divide-y divide-line">
              {books.map((entry) => (
                <li key={entry.id}>
                  <ShelfItem entry={entry} />
                </li>
              ))}
            </ul>
          </CardBody>
        </Card>
      )}
    </>
  );
}

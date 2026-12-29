import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { BookCover } from "@/components/ui/book-cover";
import { Card, CardBody } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import type { ComicKind } from "@/domain/comics";
import { genre } from "@/domain/genres";
import { bookSeries, seriesOf, type SeriesPlacement, type SeriesSource } from "@/domain/series-shelf";
import { createClient, getViewer } from "@/lib/supabase/server";
import { DetailsForm, type SeriesFields } from "./details-form";

export const metadata: Metadata = { title: "Edit details" };

type Copy = SeriesSource & {
  own_genre: string | null;
  format: string | null;
  book: { authors: string[]; cover_url: string | null; comic_kind: ComicKind | null; metron_series_id: string | null };
};

const fields = (series: SeriesPlacement | null): SeriesFields => ({
  name: series?.name ?? "",
  position: series?.position != null ? String(series.position) : "",
});

/** Everything you can change about your copy of a book: its cover art, series, genre, format and kind of comic. */
export default async function BookDetailsPage({ params }: PageProps<"/books/[bookId]/details">) {
  const { bookId } = await params;
  const supabase = await createClient();
  const viewer = await getViewer();
  const [{ data: copy }, { data: addedByMe }] = await Promise.all([
    supabase
      .from("user_books")
      .select(
        "status, updated_at, format, own_genre, series_name:own_series_name, series_position:own_series_position, book:shown_book!inner(title, subtitle, authors, cover_url, series_name, series_position, series_count, comic_kind, metron_series_id)",
      )
      .eq("user_id", viewer?.id ?? "")
      .eq("book_id", bookId)
      .maybeSingle<Copy>(),
    supabase.rpc("book_added_by_me", { p_book: bookId }),
  ]);
  if (!copy) notFound();
  const { book } = copy;
  const series = seriesOf(copy);
  // Anyone can say an ordinary book is a comic; after that, only whoever added it, unless Metron knows.
  const canSetKind = !book.comic_kind || (!book.metron_series_id && addedByMe === true);

  return (
    <div className="mx-auto w-full max-w-xl">
      <PageHeader back={{ href: `/books/${bookId}`, label: book.title }} title="Edit details" description="How this book looks and sorts in your Library." />
      <div className="flex flex-col gap-5">
        <Card>
          <CardBody className="flex items-center gap-4">
            <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-14" />
            <div className="flex min-w-0 flex-col items-start gap-1">
              <h2 className="font-medium text-ink">Cover art</h2>
              <Link href={`/books/${bookId}/cover`} className="inline-flex min-h-11 items-center text-sm font-semibold text-accent hover:underline">
                Choose cover art
              </Link>
            </div>
          </CardBody>
        </Card>
        <Card>
          <CardBody>
            <DetailsForm
              bookId={bookId}
              series={fields(series)}
              guessed={!!series && !series.confirmed}
              bookSeries={fields(bookSeries(copy))}
              genre={(copy.own_genre && genre(copy.own_genre)?.slug) || ""}
              format={copy.format ?? ""}
              kind={canSetKind ? { now: book.comic_kind } : null}
            />
          </CardBody>
        </Card>
      </div>
    </div>
  );
}

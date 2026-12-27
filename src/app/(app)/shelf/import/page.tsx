import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Button, buttonClasses } from "@/components/ui/button";
import { BookCover } from "@/components/ui/book-cover";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { dayKey, formatDay } from "@/domain/days";
import { SOURCE_LABEL } from "@/domain/imports";
import { formatCount } from "@/domain/words";
import { importOverview } from "@/lib/imports";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { confirmMatchAction, undoImportAction, useOriginalAction } from "./actions";
import { ExportImport } from "./import-flow";

export const metadata: Metadata = { title: "Import your books" };


export default async function ImportPage() {
  const [viewer, timeZone] = await Promise.all([getViewer(), getViewerTimeZone()]);
  if (!viewer) notFound();
  const { imports: history, checks: toCheck } = await importOverview(await createClient(), viewer.id);

  return (
    <>
      <PageHeader
        back={{ href: "/shelf", label: "Library" }}
        title="Bring your books"
        description="Bring your reading history from Goodreads, StoryGraph, Hardcover or Audible with the export file each one gives you: what you've read, ratings, dates, reviews and shelves."
      />
      <div className="flex flex-col gap-6">
        {toCheck.length > 0 && (
          <Card id="check" className="scroll-mt-24">
            <CardHeader>
              <CardTitle>Check {toCheck.length === 1 ? "this match" : `these ${toCheck.length} matches`}</CardTitle>
            </CardHeader>
            <CardBody className="flex flex-col gap-4">
              <p className="text-sm text-ink-muted">
                These had no ISBN, so we found them by title and author. If one is the wrong book, keep your own details instead.
              </p>
              <ul className="flex flex-col divide-y divide-line">
                {toCheck.map((row) => (
                  <li key={row.id} className="flex items-start gap-3 py-3">
                    <BookCover title={row.book.title} authors={row.book.authors} src={row.book.cover_url} className="w-12 shrink-0" />
                    <div className="flex min-w-0 flex-1 flex-col gap-1">
                      <Link href={`/books/${row.book.id}`} className="font-medium text-ink hover:underline">
                        {row.book.title}
                      </Link>
                      <p className="text-sm text-ink-muted">
                        {row.book.authors.join(", ") || "Unknown author"}
                        {row.book.published_year ? ` · ${row.book.published_year}` : ""}
                      </p>
                      {row.import_original?.title && (
                        <p className="text-xs text-ink-faint">
                          Your export said “{row.import_original.title}”
                          {row.import_original.authors?.length ? ` by ${row.import_original.authors.join(", ")}` : ""}
                        </p>
                      )}
                      <div className="mt-1 flex flex-wrap gap-2">
                        <form action={confirmMatchAction}>
                          <input type="hidden" name="entryId" value={row.id} />
                          <Button type="submit" size="sm" variant="secondary">
                            Looks right
                          </Button>
                        </form>
                        {row.import_original?.title && (
                          <form action={useOriginalAction}>
                            <input type="hidden" name="entryId" value={row.id} />
                            <Button type="submit" size="sm" variant="ghost">
                              Wrong book, use my details
                            </Button>
                          </form>
                        )}
                      </div>
                    </div>
                  </li>
                ))}
              </ul>
            </CardBody>
          </Card>
        )}

        <Card id="import" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>From Goodreads, StoryGraph, Hardcover or Audible</CardTitle>
          </CardHeader>
          <CardBody>
            <ExportImport />
          </CardBody>
        </Card>

        <Card id="export" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Take your library elsewhere</CardTitle>
          </CardHeader>
          <CardBody className="flex flex-col gap-4">
            <p className="text-sm text-ink-muted">
              Download your library as a Goodreads-format file: your shelves, ratings, finish dates, reviews and custom shelves. Goodreads,
              StoryGraph and Hardcover all accept it.
            </p>
            <ol className="list-decimal space-y-1 pl-5 text-sm text-ink-muted">
              <li>Download the file below.</li>
              <li>
                On Goodreads, open{" "}
                <a href="https://www.goodreads.com/review/import" target="_blank" rel="noreferrer" className="underline hover:text-ink">
                  Import and export
                </a>{" "}
                and choose the file under <span className="text-ink">Import books from a CSV file</span>.
              </li>
            </ol>
            <div>
              <a href="/api/v1/me/export/goodreads" download className={buttonClasses({ variant: "secondary" })}>
                Download your library (Goodreads format)
              </a>
            </div>
          </CardBody>
        </Card>

        {history.length > 0 && (
          <Card id="history" className="scroll-mt-24">
            <CardHeader>
              <CardTitle>Your imports</CardTitle>
            </CardHeader>
            <CardBody>
              <ul className="flex flex-col divide-y divide-line">
                {history.map((imp) => (
                  <li key={imp.id} className="flex flex-wrap items-center justify-between gap-3 py-3">
                    <div className="min-w-0">
                      <p className="text-sm text-ink">
                        {SOURCE_LABEL[imp.source]} · {formatDay(dayKey(imp.created_at, timeZone), { month: "short", day: "numeric", year: "numeric" })}
                      </p>
                      <p className="text-xs text-ink-muted">
                        {imp.undone_at
                          ? "Undone"
                          : `${formatCount(imp.added)} added${imp.merged ? `, ${formatCount(imp.merged)} filled in` : ""}`}
                        {imp.file_name ? ` · ${imp.file_name}` : ""}
                      </p>
                    </div>
                    {!imp.undone_at && imp.added > 0 && (
                      <form action={undoImportAction}>
                        <input type="hidden" name="importId" value={imp.id} />
                        <Button type="submit" size="sm" variant="ghost" className="text-danger">
                          Undo this import
                        </Button>
                      </form>
                    )}
                  </li>
                ))}
              </ul>
              <p className="mt-2 text-xs text-ink-faint">
                Undo removes the books and shelves an import added. Books you&apos;ve logged progress on since stay.
              </p>
            </CardBody>
          </Card>
        )}
      </div>
    </>
  );
}

import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { loadBookRatings } from "@/lib/discovery";
import { createClient } from "@/lib/supabase/server";

const PACE: Record<string, string> = { slow: "slow-paced", medium: "medium-paced", fast: "fast-paced" };

function Line({ value, label, children }: { value: string; label: string; children?: React.ReactNode }) {
  return (
    <li className="flex flex-col gap-0.5 py-3">
      <span className="flex items-baseline gap-2">
        <span className="font-display text-2xl font-semibold text-ink">{value}</span>
        <span className="text-sm text-ink-muted">{label}</span>
      </span>
      {children}
    </li>
  );
}

/**
 * "What readers say": Book Worms readers (numbers only, no names), Open Library and Google
 * Books ratings, each with its source named and linked. Loads after the page, since the
 * outside sources can be slow.
 */
export async function WhatReadersSay({ bookId }: { bookId: string }) {
  const supabase = await createClient();
  const { data: book } = await supabase
    .from("books")
    .select("id, title, authors, isbn13, open_library_id")
    .eq("id", bookId)
    .maybeSingle<{
      id: string;
      title: string;
      authors: string[];
      isbn13: string | null;
      open_library_id: string | null;
    }>();
  if (!book) return null;
  const { bookWorms, openLibrary, google } = await loadBookRatings(supabase, book);
  if (!bookWorms && !openLibrary && !google) return null;

  return (
    <Card>
      <CardHeader>
        <CardTitle>What readers say</CardTitle>
      </CardHeader>
      <CardBody className="pt-1">
        <ul className="flex flex-col divide-y divide-line">
          {bookWorms && (
            <Line
              value={bookWorms.average != null ? `${bookWorms.average.toFixed(1)}★` : `${bookWorms.readers}`}
              label={
                bookWorms.average != null
                  ? `from ${bookWorms.ratingsCount} Book Worms ${bookWorms.ratingsCount === 1 ? "rating" : "ratings"}`
                  : `Book Worms ${bookWorms.readers === 1 ? "reader" : "readers"}`
              }
            >
              {(bookWorms.moods.length > 0 || bookWorms.pace) && (
                <span className="text-xs text-ink-faint">
                  Readers call it{" "}
                  {[...bookWorms.moods, bookWorms.pace ? PACE[bookWorms.pace] : null].filter(Boolean).join(", ")}
                </span>
              )}
            </Line>
          )}
          {openLibrary && (
            <Line
              value={
                openLibrary.count > 0
                  ? `${openLibrary.average.toFixed(1)}★`
                  : (openLibrary.wantToRead ?? 0).toLocaleString()
              }
              label={openLibrary.count > 0 ? `from ${openLibrary.count.toLocaleString()} ratings` : "want to read it"}
            >
              <span className="text-xs text-ink-faint">
                {openLibrary.count > 0 && openLibrary.wantToRead
                  ? `${openLibrary.wantToRead.toLocaleString()} want to read it · `
                  : ""}
                <a href={openLibrary.url} target="_blank" rel="noreferrer" className="underline hover:text-ink">
                  Open Library
                </a>
              </span>
            </Line>
          )}
          {google && (
            <Line value={`${google.average.toFixed(1)}★`} label={`from ${google.count.toLocaleString()} ratings`}>
              <span className="text-xs text-ink-faint">
                {google.url ? (
                  <a href={google.url} target="_blank" rel="noreferrer" className="underline hover:text-ink">
                    Google Books
                  </a>
                ) : (
                  "Google Books"
                )}{" "}
                · Powered by Google
              </span>
            </Line>
          )}
        </ul>
      </CardBody>
    </Card>
  );
}

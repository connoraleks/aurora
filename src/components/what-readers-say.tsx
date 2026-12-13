import { Card } from "@/components/ui/card";
import { compactCount } from "@/domain/book-page";
import { getBookRatings } from "@/lib/book-details";

const PACE: Record<string, string> = { slow: "slow-paced", medium: "medium-paced", fast: "fast-paced" };

function Source({ value, star = true, name, note, href }: { value: string; star?: boolean; name: string; note: string; href?: string | null }) {
  return (
    <li className="flex min-w-0 flex-1 flex-col gap-0.5">
      <span className="flex items-baseline gap-1">
        <span className="font-display text-2xl font-semibold text-ink">{value}</span>
        {star && (
          <span className="text-accent" aria-hidden>
            ★
          </span>
        )}
      </span>
      {href ? (
        <a href={href} target="_blank" rel="noreferrer" className="text-xs font-semibold text-ink underline-offset-2 hover:underline">
          {name}
        </a>
      ) : (
        <span className="text-xs font-semibold text-ink">{name}</span>
      )}
      <span className="text-xs text-ink-faint">{note}</span>
    </li>
  );
}

/**
 * "What readers say": Book Worms readers (numbers only, no names), Open Library and Google
 * Books ratings side by side, each with its source named and linked. Loads after the page,
 * since the outside sources can be slow.
 */
export async function WhatReadersSay({ bookId, id }: { bookId: string; id?: string }) {
  const ratings = await getBookRatings(bookId);
  if (!ratings) return null;
  const { bookWorms, openLibrary, google } = ratings;
  if (!bookWorms && !openLibrary && !google) return null;
  const words = bookWorms ? [...bookWorms.moods, bookWorms.pace ? PACE[bookWorms.pace] : null].filter(Boolean) : [];

  return (
    <Card id={id} className="flex scroll-mt-24 flex-col gap-3 p-5">
      <h2 className="font-display text-lg font-semibold tracking-tight text-ink">What readers say</h2>
      <ul className="flex gap-3">
        {bookWorms &&
          (bookWorms.average != null ? (
            <Source
              value={bookWorms.average.toFixed(1)}
              name="Book Worms"
              note={`${bookWorms.ratingsCount} ${bookWorms.ratingsCount === 1 ? "rating" : "ratings"}`}
            />
          ) : (
            <Source value={String(bookWorms.readers)} star={false} name="Book Worms" note={bookWorms.readers === 1 ? "reader" : "readers"} />
          ))}
        {openLibrary &&
          (openLibrary.count > 0 ? (
            <Source
              value={openLibrary.average.toFixed(1)}
              name="Open Library"
              note={`${openLibrary.count.toLocaleString()} ratings`}
              href={openLibrary.url}
            />
          ) : (
            <Source
              value={compactCount(openLibrary.wantToRead ?? 0)}
              star={false}
              name="Open Library"
              note="want to read it"
              href={openLibrary.url}
            />
          ))}
        {google && (
          <Source value={google.average.toFixed(1)} name="Google Books" note={`${google.count.toLocaleString()} ratings`} href={google.url} />
        )}
      </ul>
      {(words.length > 0 || (openLibrary && openLibrary.count > 0 && openLibrary.wantToRead) || google) && (
        <p className="text-xs text-ink-faint">
          {words.length > 0 && `Book Worms readers call it ${words.join(", ")}. `}
          {openLibrary && openLibrary.count > 0 && openLibrary.wantToRead
            ? `${openLibrary.wantToRead.toLocaleString()} want to read it on Open Library. `
            : ""}
          {google && "Google rating powered by Google."}
        </p>
      )}
    </Card>
  );
}

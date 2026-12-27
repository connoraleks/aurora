import { FoldArrow } from "@/app/(app)/books/[bookId]/more-list";
import { OpenWhenLinked } from "@/app/(app)/books/[bookId]/open-when-linked";
import { compactCount } from "@/domain/book-page";
import { formatCount } from "@/domain/words";
import { getBookRatings } from "@/lib/book-details";

const PACE: Record<string, string> = { slow: "slow-paced", medium: "medium-paced", fast: "fast-paced" };

function Source({ value, star = true, name, note, href }: { value: string; star?: boolean; name: string; note: string; href?: string | null }) {
  return (
    <li className="flex min-w-0 flex-1 flex-col gap-0.5">
      <span className="flex items-baseline gap-1">
        <span className="font-display text-2xl font-semibold text-ink">{value}</span>
        {star && (
          <span className="font-semibold text-accent" aria-hidden>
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
 * What readers say, folded into "About this book": one line of ratings (Book Worms readers,
 * then the outside source), which unfolds to every source side by side, each named and
 * linked, with what Book Worms readers call the book. Loads after the page, since the
 * outside sources can be slow. Same as BookReadersFold in the iPhone app.
 */
export async function ReadersFold({ bookId, id }: { bookId: string; id: string }) {
  const ratings = await getBookRatings(bookId);
  if (!ratings) return null;
  const { bookWorms, openLibrary, google } = ratings;
  if (!bookWorms && !openLibrary && !google) return null;
  const words = bookWorms ? [...bookWorms.moods, bookWorms.pace ? PACE[bookWorms.pace] : null].filter(Boolean) : [];
  // The line names at most two sources; Google's only when it is the only one with stars.
  const line = [
    bookWorms?.average != null ? { value: bookWorms.average.toFixed(1), name: "Book Worms" } : null,
    openLibrary && openLibrary.count > 0 ? { value: openLibrary.average.toFixed(1), name: "Open Library" } : null,
  ].filter((x): x is { value: string; name: string } => x !== null);
  if (line.length === 0 && google) line.push({ value: google.average.toFixed(1), name: "Google Books" });

  return (
    <div className="flex flex-col border-t border-line pt-1">
      <details id={id} className="group/readers scroll-mt-24">
        <summary className="flex min-h-11 cursor-pointer list-none items-center gap-x-4 text-sm [&::-webkit-details-marker]:hidden">
          <span className="sr-only">What readers say: </span>
          {line.length === 0 && <span className="text-ink-muted">What readers say</span>}
          {line.map((s) => (
            <span key={s.name} className="flex items-baseline gap-1 whitespace-nowrap">
              <span className="font-semibold text-accent" aria-hidden>
                ★
              </span>
              <span className="font-semibold text-ink">{s.value}</span>
              <span className="text-xs text-ink-faint">{s.name}</span>
            </span>
          ))}
          <FoldArrow className="ml-auto group-open/readers:rotate-90" />
        </summary>
        <OpenWhenLinked id={id} />
        <div className="flex flex-col gap-3 pt-2">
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
                  note={`${formatCount(openLibrary.count)} ratings`}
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
              <Source value={google.average.toFixed(1)} name="Google Books" note={`${formatCount(google.count)} ratings`} href={google.url} />
            )}
          </ul>
          {((openLibrary && openLibrary.count > 0 && openLibrary.wantToRead) || google) && (
            <p className="text-xs text-ink-faint">
              {openLibrary && openLibrary.count > 0 && openLibrary.wantToRead
                ? `${formatCount(openLibrary.wantToRead)} want to read it on Open Library. `
                : ""}
              {google && "Google rating powered by Google."}
            </p>
          )}
        </div>
      </details>
      {/* Outside the fold: shown whether or not the sources are open. */}
      {words.length > 0 && <p className="pb-0.5 text-xs text-ink-faint">Book Worms readers call it {words.join(", ")}.</p>}
    </div>
  );
}

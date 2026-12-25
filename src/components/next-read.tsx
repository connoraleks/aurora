import Link from "next/link";
import { openSuggestionAction, wantToReadAction } from "@/app/(app)/shelf/discover/actions";
import { RatingChip } from "@/components/suggestion-card";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink, buttonClasses } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PendingButton } from "@/components/ui/pending-button";
import { PICK_VOTE_PATH } from "@/domain/pick-vote";
import { loadDiscover } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";

function Nothing() {
  return (
    <EmptyState
      title="Nothing on the go"
      action={
        <ButtonLink href="/search?type=books" size="sm">
          Add a book
        </ButtonLink>
      }
    >
      Log pages, percent or audiobook time, whatever you&apos;re reading on.
    </EmptyState>
  );
}

/**
 * Home, between books: three picks from Discover instead of an empty box. Friends' picks
 * come first, then more of what you loved, then trending. `quiet` while Getting started is
 * already asking a new reader to add a book: no second and third "Add a book" here.
 */
export async function NextReadCard({ quiet = false }: { quiet?: boolean }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return quiet ? null : <Nothing />;
  const rows = await loadDiscover(supabase, viewer.id, { quick: true });
  const picks = rows.flatMap((r) => r.items).slice(0, 3);
  if (picks.length === 0) return quiet ? null : <Nothing />;
  return (
    <Card>
      <CardHeader>
        <CardTitle>Find your next read</CardTitle>
        <Link href="/shelf/discover" className="tap-target text-sm text-ink-muted hover:text-ink">
          See more →
        </Link>
      </CardHeader>
      <CardBody className="pt-3">
        <ul className="flex flex-col divide-y divide-line">
          {picks.map((item) => {
            const fields = (
              <>
                {item.bookId && <input type="hidden" name="bookId" value={item.bookId} />}
                <input type="hidden" name="candidate" value={JSON.stringify(item.candidate)} />
              </>
            );
            return (
              <li key={item.key} className="flex items-center gap-4 py-3">
                <form action={openSuggestionAction} className="shrink-0">
                  {fields}
                  <button type="submit" aria-label={`Open ${item.candidate.title}`}>
                    <BookCover
                      title={item.candidate.title}
                      authors={item.candidate.authors}
                      src={item.candidate.coverUrl}
                      className="w-12"
                    />
                  </button>
                </form>
                <div className="flex min-w-0 flex-1 flex-col gap-0.5">
                  <p className="truncate font-display text-base font-semibold text-ink">{item.candidate.title}</p>
                  <p className="truncate text-xs font-semibold text-accent">{item.reason}</p>
                  {item.rating && <RatingChip rating={item.rating} />}
                </div>
                <form action={wantToReadAction} className="shrink-0">
                  {fields}
                  <PendingButton type="submit" className={buttonClasses({ size: "sm", variant: "secondary" })}>
                    Want to read
                  </PendingButton>
                </form>
              </li>
            );
          })}
        </ul>
        {!quiet && (
          <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 border-t border-line pt-3">
            <ButtonLink href="/search?type=books" size="sm" variant="ghost" edge="start">
              Add a book you&apos;re starting
            </ButtonLink>
            <ButtonLink href={PICK_VOTE_PATH} size="sm" variant="ghost" className="max-[359px]:-ml-3.5">
              Let friends pick
            </ButtonLink>
          </div>
        )}
      </CardBody>
    </Card>
  );
}

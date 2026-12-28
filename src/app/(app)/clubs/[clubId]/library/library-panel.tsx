import Link from "next/link";
import { BookCoverLink, BookTitleLink } from "@/components/book-links";
import { PersonLink, PersonPhotoLink } from "@/components/person-link";
import { StoreRow } from "@/components/store-row";
import { AskFirstButton } from "@/components/ui/ask-first";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { Cross } from "@/components/ui/menu-icons";
import { filesOf } from "@/domain/book-lending";
import type { ClubFile } from "@/domain/book-lending-answers";
import { FREE_NOTE, placesIn, placeText, yourPlaceText, type LibraryCopy } from "@/domain/club-library";
import { dayKey, shortDay } from "@/domain/days";
import { librivoxPage, standardEbooksPage } from "@/domain/get-a-copy";
import type { ClubLibraryBook } from "@/lib/club-library";
import type { ClubDetail } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { removeFreeBookAction } from "./actions";
import { BorrowCard } from "./borrow-card";

/** One book of the club's library: how you'd open it, whose copy you can borrow, and where everyone is. */
export async function LibraryPanel({
  club,
  viewerId,
  bookId,
  read,
  free,
  lent,
  copies,
  closeHref,
}: {
  club: ClubDetail;
  viewerId: string;
  bookId: string;
  /** The club is reading it, or it's up next. */
  read: ClubDetail["currentBooks"][number] | null;
  /** It's one of the free books. */
  free: ClubLibraryBook | null;
  /** What members share with the club. */
  lent: readonly ClubFile[];
  copies: readonly LibraryCopy[];
  closeHref: string;
}) {
  const book = read?.book ?? free?.book ?? lent.find((f) => f.book.id === bookId)?.book;
  if (!book) return null;
  const files = filesOf(lent, book.id, viewerId);
  const mine = copies.find((c) => c.book_id === book.id && c.user_id === viewerId) ?? null;
  const places = placesIn(book.id, copies);
  const person = (id: string) => club.members.find((m) => m.user_id === id)?.profile ?? null;
  const eyebrow = read ? (read.status === "current" ? "The club is reading" : "Up next") : free ? "Free for everyone" : "To borrow";
  const year = free?.book.published_year ?? files[0]?.book.published_year;
  const timeZone = await getViewerTimeZone();
  const details = [book.authors.join(", "), read ? null : year, yourPlaceText(mine)].filter(Boolean).join(" · ");

  return (
    <>
      <div className="flex items-center gap-4">
        <BookCoverLink book={book} className="w-20" />
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="text-xs font-semibold text-ink-muted">{eyebrow}</span>
          <BookTitleLink book={book} className="text-2xl text-balance" />
          <span className="text-sm text-ink-muted">{details}</span>
        </div>
        <Link
          href={closeHref}
          scroll={false}
          aria-label="Close"
          className="tap-target hidden size-9 shrink-0 place-items-center self-start rounded-full border border-line bg-surface text-ink-muted hover:border-line-strong hover:text-ink lg:grid"
        >
          <Cross />
        </Link>
      </div>

      {files.length > 0 && (
        <BorrowCard
          clubId={club.id}
          viewerId={viewerId}
          isAdmin={club.myRole !== "member"}
          files={files}
          owners={Object.fromEntries(files.map((f) => [f.owner_id, person(f.owner_id)?.display_name ?? "A member"]))}
          timeZone={timeZone}
        />
      )}
      {free ? <FreeEditions book={free.book} /> : read && <YourCopies bookId={book.id} mine={mine} />}

      {(places.length > 0 || free) && (
        <Card>
          <CardBody className="flex flex-col gap-1">
            <h3 className="font-display text-lg font-semibold">In the club</h3>
            {places.length > 0 ? (
              <ul className="flex flex-col divide-y divide-line">
                {places.map((p) => (
                  <li key={p.user_id} className="flex items-center gap-3 py-2.5">
                    <PersonPhotoLink person={person(p.user_id)} name="Member" className="self-center" />
                    <PersonLink username={person(p.user_id)?.username} className="min-w-0 flex-1 truncate font-medium">
                      {p.user_id === viewerId ? "You" : (person(p.user_id)?.display_name ?? "Member")}
                    </PersonLink>
                    <span className="text-sm text-ink-muted tabular-nums">{placeText(p)}</span>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="py-1 text-sm text-ink-muted">Nobody has started it yet.</p>
            )}
            {free && <Added club={club} free={free} viewerId={viewerId} />}
          </CardBody>
        </Card>
      )}

      <p className="text-sm text-ink-muted">{free ? `${FREE_NOTE} In the iPhone app, the ebook opens right in Book Worms.` : files.length > 0 ? "The club sees your progress, and never the books you don't share." : "Everyone opens their own copy. The club only sees your progress."}</p>
    </>
  );
}

function FreeEditions({ book }: { book: ClubLibraryBook["book"] }) {
  return (
    <Card>
      <CardBody className="py-2 sm:py-2">
        <ul className="divide-y divide-line">
          {book.standard_ebooks_id && (
            <li>
              <StoreRow store="standard_ebooks" monogram="SE" name="Ebook" detail="Standard Ebooks" url={standardEbooksPage(book.standard_ebooks_id)} />
            </li>
          )}
          {book.librivox_id && (
            <li>
              <StoreRow store="librivox" monogram="LV" name="Audiobook" detail="LibriVox · read by volunteers" url={librivoxPage(book.librivox_id)} />
            </li>
          )}
        </ul>
      </CardBody>
    </Card>
  );
}

function YourCopies({ bookId, mine }: { bookId: string; mine: LibraryCopy | null }) {
  const started = mine?.status === "reading" || mine?.status === "finished";
  return (
    <Card>
      <CardBody className="flex flex-col gap-3">
        <h3 className="font-display text-lg font-semibold">Your copies</h3>
        <p className="text-sm text-ink-muted">Ebooks and audiobooks you own open in the iPhone app, from your own storage.</p>
        <div className="flex flex-wrap gap-2">
          <ButtonLink href={`/books/${bookId}#log`} size="sm" variant={started ? "primary" : "secondary"} className={started ? undefined : "order-last"}>
            {started ? "Log progress" : "Start reading"}
          </ButtonLink>
          <ButtonLink href={`/books/${bookId}#copy`} size="sm" variant={started ? "secondary" : "primary"}>
            Get a copy
          </ButtonLink>
        </div>
      </CardBody>
    </Card>
  );
}

/** "Ana added it Dec 20", with Remove for her and the admins. */
async function Added({ club, free, viewerId }: { club: ClubDetail; free: ClubLibraryBook; viewerId: string }) {
  const by = club.members.find((m) => m.user_id === free.added_by);
  const day = shortDay(dayKey(free.created_at, await getViewerTimeZone()));
  const who = free.added_by === viewerId ? "You" : by?.profile?.display_name;
  const canRemove = free.added_by === viewerId || club.myRole !== "member";
  return (
    <div className="flex flex-wrap items-center justify-between gap-2 border-t border-line pt-3">
      <span className="text-sm text-ink-muted">{who ? `${who} added it ${day}` : `Added ${day}`}</span>
      {canRemove && (
        <AskFirstButton
          label="Remove"
          ariaLabel={`Remove ${free.book.title} from the club library`}
          edge="end"
          question={`Take ${free.book.title} out of the club library?`}
          detail="Anyone reading it keeps their copy and their place."
          confirmLabel="Remove"
          danger
          action={removeFreeBookAction}
          fields={{ clubId: club.id, bookId: free.book.id }}
        />
      )}
    </div>
  );
}

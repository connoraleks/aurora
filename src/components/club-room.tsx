import Link from "next/link";
import { BookMenu } from "@/components/book-menu";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { MorphCover } from "@/components/cover-morph";
import { HeaderPicture, ThemedHeader } from "@/components/profile-space";
import { GearIcon } from "@/components/settings-link";
import { KeepsakeMark, shelfProps } from "@/components/shelf-look";
import { Star } from "@/components/star-rating";
import { LitBook } from "@/components/ui/book-cover";
import { Card, CardBody } from "@/components/ui/card";
import { type ClubLook } from "@/domain/club-look";
import { PAST_WORDS } from "@/domain/club-past-books";
import type { RoomLook, RoomStat } from "@/domain/club-room";
import type { SpaceBook } from "@/domain/profile-space";
import { KEEPSAKE_INFO, type Keepsake } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";

/** A club book on its shelf, with the month the club read it under it. */
export interface ShelfBook extends SpaceBook {
  /** "Mar 2024"; null when nobody remembers. */
  when: string | null;
}

function RoomBook({ book, favorite }: { book: ShelfBook; favorite: boolean }) {
  return (
    <li className="room-place">
      <BookMenu bookId={book.id} title={book.title} compact>
        <Link href={`/books/${book.id}`} title={book.title} className="relative block rounded-[6px]">
          <LitBook>
            <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
          </LitBook>
          {favorite && (
            <span className="room-star" title={PAST_WORDS.favorite}>
              <Star fill={1} />
              <span className="sr-only">, {PAST_WORDS.favorite.toLowerCase()}</span>
            </span>
          )}
        </Link>
      </BookMenu>
      {book.when && <span className="room-when">{book.when}</span>}
    </li>
  );
}

/** An end of a board. With nothing there it still takes its room, so the books of both boards stand under each other. */
function RoomEnd({ keepsake, inner }: { keepsake: Keepsake | undefined; inner: boolean }) {
  return keepsake && !inner ? (
    <li className="room-keepsake">
      <KeepsakeMark keepsake={keepsake} title={KEEPSAKE_INFO[keepsake].name} className="w-full" />
    </li>
  ) : (
    <li aria-hidden className="room-keepsake" data-inner={inner || undefined} />
  );
}

/**
 * The club's shelf: the books it read together, latest first, three to a board on a phone and all
 * six on one where there's room, with a keepsake at each end and a star on its favorite.
 */
export function BookShelf({ look, books, favorite = null }: { look: RoomLook; books: ShelfBook[]; favorite?: string | null }) {
  const boards = books.length > 3 ? [books.slice(0, 3), books.slice(3)] : [books];
  return (
    <div className="room-shelf">
      <div className="room-rows">
        {boards.map((board, i) => (
          <div key={i} className="room-row">
            <div aria-hidden className="room-board" {...shelfProps({ shelf: look.shelf, back: "none", edge: "thin" })} />
            <ul className="room-things">
              <RoomEnd keepsake={look.keepsakes[0]} inner={i > 0} />
              {board.map((book) => (
                <RoomBook key={book.id} book={book} favorite={book.id === favorite} />
              ))}
              {books.length === 0 && (
                <li aria-hidden className="room-place">
                  <span className="room-empty" />
                </li>
              )}
              <RoomEnd keepsake={look.keepsakes[1]} inner={i < boards.length - 1} />
            </ul>
          </div>
        ))}
      </div>
    </div>
  );
}

export interface RoomMember {
  id: string;
  username: string | null;
  name: string;
  avatar_url: string | null;
}

/**
 * The top of a club's page, the same on every tab: its books across it as a profile has its
 * reader's, and its emblem hanging up into them beside its name and motto.
 */
export function ClubHeader({ name, look, banner, settingsPath }: { name: string; look: ClubLook; banner: SpaceBook[]; settingsPath: string }) {
  return (
    <ThemedHeader banner={banner} className="club-header">
      <div className="flex items-center gap-3.5 group-data-banner/header:items-end group-data-banner/header:pt-1.5 md:min-h-13.5 md:pr-96 md:group-data-banner/header:pr-84">
        {look.emblem && (
          <HeaderPicture>
            <ClubEmblem look={look} clubName={name} size={68} className="shrink-0 drop-shadow-lg" />
          </HeaderPicture>
        )}
        <div className="flex min-w-0 flex-1 flex-col gap-1.5">
          <h1 className="pr-10 font-display text-[1.75rem] leading-tight font-semibold tracking-tight text-balance break-words group-data-banner/header:pr-0">{name}</h1>
          <ClubMotto look={look} />
        </div>
      </div>
      <Link
        href={settingsPath}
        aria-label="Club settings"
        title="Club settings"
        className="tap-target absolute top-3.5 right-3.5 md:group-not-data-banner/header:top-7.5 md:group-not-data-banner/header:right-90 grid size-9 place-items-center rounded-full border border-line bg-surface-raised text-ink-muted hover:border-line-strong hover:text-ink"
      >
        <GearIcon size={18} />
      </Link>
    </ThemedHeader>
  );
}

/** "3 club books done · 124 books read · 21 in common · 17 days together", in one row where it fits. */
export function RoomStats({ stats }: { stats: RoomStat[] }) {
  if (stats.length === 0) return null;
  return (
    <Card>
      <CardBody className="py-4">
        {/* A new club has two numbers: they stay together. */}
        <dl className={cn("flex flex-wrap gap-y-3", stats.length > 2 ? "justify-between gap-x-4" : "gap-x-12")}>
          {stats.map((s) => (
            <div key={s.label} className="flex flex-col">
              <dd className="font-display text-2xl leading-tight font-semibold tracking-tight text-ink tabular-nums">{s.value}</dd>
              <dt className="order-last text-xs text-ink-muted">{s.label}</dt>
            </div>
          ))}
        </dl>
      </CardBody>
    </Card>
  );
}

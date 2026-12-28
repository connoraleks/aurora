import Link from "next/link";
import type { ReactNode } from "react";
import { AchievementStamp } from "@/components/achievement-stamp";
import { BookMenu } from "@/components/book-menu";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { MorphCover } from "@/components/cover-morph";
import { PersonLink } from "@/components/person-link";
import { KeepsakeMark, shelfProps } from "@/components/shelf-look";
import { Avatar } from "@/components/ui/avatar";
import { LitBook } from "@/components/ui/book-cover";
import { type ClubLook } from "@/domain/club-look";
import { roomPortraits, type RoomLook, type RoomStat } from "@/domain/club-room";
import { sealGlyph, sealLabel, type QuestRow } from "@/domain/competition";
import type { SpaceBook } from "@/domain/profile-space";
import { KEEPSAKE_INFO, type Keepsake } from "@/domain/shelf-look";
import { formatCount } from "@/domain/words";

/** A lit shelf from one edge of its card to the other, with whatever stands on it. */
export function RoomShelf({ look, label, children }: { look: RoomLook; label?: string; children: ReactNode }) {
  return (
    <div className="room-shelf" role={label ? "group" : undefined} aria-label={label}>
      <div className="room-things">{children}</div>
      <div aria-hidden className="room-board" {...shelfProps({ shelf: look.shelf, back: "none", edge: "thin" })} />
    </div>
  );
}

function RoomBook({ book, lit = false }: { book: SpaceBook; lit?: boolean }) {
  return (
    <BookMenu bookId={book.id} title={book.title} compact className="flex-none">
      {/* This week's book has its name under the shelf, linked to the same page: one stop is enough. */}
      <Link href={`/books/${book.id}`} title={book.title} className="block rounded-[6px]" {...(lit ? { tabIndex: -1, "aria-hidden": true } : {})}>
        <span className="room-book" data-lit={lit || undefined}>
          <LitBook>
            <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
          </LitBook>
        </span>
      </Link>
    </BookMenu>
  );
}

function RoomKeepsake({ keepsake }: { keepsake: Keepsake | undefined }) {
  // An empty end still takes its room, so the book in the middle stays in the middle.
  return keepsake ? <KeepsakeMark keepsake={keepsake} title={KEEPSAKE_INFO[keepsake].name} className="room-keepsake" /> : <span aria-hidden className="room-keepsake" />;
}

/** Where this week's book would stand, on a shelf with nothing to put on it yet. */
function EmptyPlace({ path }: { path: string | null }) {
  // The words and the button to choose one are right under the shelf.
  return path ? (
    <Link href={path} tabIndex={-1} aria-hidden className="room-book room-empty hover:text-ink">
      <span className="text-3xl font-light">+</span>
    </Link>
  ) : (
    <span aria-hidden className="room-book room-empty" />
  );
}

/** The club's emblem, name and motto, at the head of its room. */
export function RoomHeading({ name, look }: { name: string; look: ClubLook }) {
  return (
    // Room for the gear at the top right.
    <div className="flex items-center gap-3.5 pr-10">
      <ClubEmblem look={look} clubName={name} size={76} className="shrink-0 drop-shadow-lg" />
      <div className="flex min-w-0 flex-col gap-1.5">
        <h1 className="font-display text-[1.75rem] leading-tight font-semibold tracking-tight text-balance break-words">{name}</h1>
        <ClubMotto look={look} />
      </div>
    </div>
  );
}

/** The top shelf: this week's book in the light, a book on each side of it and a keepsake at each end. */
export function BookShelf({ look, books, choosePath }: { look: RoomLook; books: { before: SpaceBook | null; current: SpaceBook | null; after: SpaceBook | null; middle: SpaceBook | null }; choosePath: string | null }) {
  const { before, current, after, middle } = books;
  return (
    <RoomShelf look={look}>
      <RoomKeepsake keepsake={look.keepsakes[0]} />
      {before && <RoomBook book={before} />}
      {current ? <RoomBook book={current} lit /> : middle ? <RoomBook book={middle} /> : <EmptyPlace path={choosePath} />}
      {after && <RoomBook book={after} />}
      <RoomKeepsake keepsake={look.keepsakes[1]} />
    </RoomShelf>
  );
}

export interface RoomMember {
  id: string;
  username: string | null;
  name: string;
  avatar_url: string | null;
}

/** The second shelf: the seals the club has earned, and its members' portraits in gold frames. */
export function PortraitShelf({ look, seals, members, peoplePath }: { look: RoomLook; seals: QuestRow[]; members: RoomMember[]; peoplePath: string }) {
  const shown = roomPortraits(seals, members);
  return (
    <RoomShelf look={look} label="Seals and members">
      {shown.seals.map((q) => (
        <span key={q.id} title={sealLabel(q)} className="grid flex-none place-items-end">
          <AchievementStamp glyph={sealGlyph(q.kind)} tone="gold" size={54} label={sealLabel(q)} className="room-seal" />
        </span>
      ))}
      {shown.members.map((m) => (
        <PersonLink key={m.id} username={m.username} className="room-frame">
          <Avatar name={m.name} src={m.avatar_url} />
        </PersonLink>
      ))}
      {shown.more > 0 && (
        <Link href={peoplePath} aria-label={`${formatCount(shown.more)} more members`} className="room-frame">
          <span className="grid place-items-center bg-surface-raised text-sm font-semibold text-ink">+{formatCount(shown.more)}</span>
        </Link>
      )}
    </RoomShelf>
  );
}

/** "124 books read · 21 in common · 17 days together". */
export function RoomStats({ stats }: { stats: RoomStat[] }) {
  if (stats.length === 0) return null;
  return (
    <dl className="flex flex-wrap justify-between gap-x-6 gap-y-3 sm:justify-start sm:gap-x-12">
      {stats.map((s) => (
        <div key={s.label} className="flex flex-col">
          <dd className="font-display text-2xl leading-tight font-semibold tracking-tight text-ink tabular-nums">{s.value}</dd>
          <dt className="order-last text-xs text-ink-muted">{s.label}</dt>
        </div>
      ))}
    </dl>
  );
}


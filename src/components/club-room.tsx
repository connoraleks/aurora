import Link from "next/link";
import type { ReactNode } from "react";
import { AchievementStamp } from "@/components/achievement-stamp";
import { BookMenu } from "@/components/book-menu";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { MorphCover } from "@/components/cover-morph";
import { PersonLink } from "@/components/person-link";
import { GearIcon } from "@/components/settings-link";
import { KeepsakeMark, shelfProps } from "@/components/shelf-look";
import { Star } from "@/components/star-rating";
import { Avatar } from "@/components/ui/avatar";
import { LitBook } from "@/components/ui/book-cover";
import { Card, CardBody } from "@/components/ui/card";
import { type ClubLook } from "@/domain/club-look";
import { PAST_WORDS } from "@/domain/club-past-books";
import { roomPortraits, type RoomLook, type RoomStat } from "@/domain/club-room";
import { sealGlyph, sealLabel, type QuestRow } from "@/domain/competition";
import type { SpaceBook } from "@/domain/profile-space";
import { KEEPSAKE_INFO, type Keepsake } from "@/domain/shelf-look";
import { formatCount } from "@/domain/words";
import { cn } from "@/lib/cn";

/** A lit shelf from one edge of its card to the other, with whatever stands on it. */
export function RoomShelf({ look, label, children }: { look: RoomLook; label?: string; children: ReactNode }) {
  return (
    <div className="room-shelf" role={label ? "group" : undefined} aria-label={label}>
      <div className="room-things">{children}</div>
      <div aria-hidden className="room-board" {...shelfProps({ shelf: look.shelf, back: "none", edge: "thin" })} />
    </div>
  );
}

function RoomBook({ book, large = false, favorite = false }: { book: SpaceBook; large?: boolean; favorite?: boolean }) {
  return (
    <BookMenu bookId={book.id} title={book.title} compact className="flex-none">
      <Link href={`/books/${book.id}`} title={book.title} className="block rounded-[6px]">
        <span className="room-book" data-lit={large || undefined}>
          <LitBook>
            <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-full" />
          </LitBook>
          {favorite && (
            <span className="room-star" title={PAST_WORDS.favorite}>
              <Star fill={1} />
              <span className="sr-only">, {PAST_WORDS.favorite.toLowerCase()}</span>
            </span>
          )}
        </span>
      </Link>
    </BookMenu>
  );
}

function RoomKeepsake({ keepsake }: { keepsake: Keepsake | undefined }) {
  // An empty end still takes its room, so the books stay in the middle.
  return keepsake ? <KeepsakeMark keepsake={keepsake} title={KEEPSAKE_INFO[keepsake].name} className="room-keepsake" /> : <span aria-hidden className="room-keepsake" />;
}

/** The club's emblem, name and motto over its page, with the gear beside them. */
export function RoomHeading({ name, look, settingsPath }: { name: string; look: ClubLook; settingsPath: string }) {
  return (
    <header className="flex items-center gap-3.5">
      <ClubEmblem look={look} clubName={name} size={68} className="shrink-0 drop-shadow-lg" />
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <h1 className="font-display text-[1.75rem] leading-tight font-semibold tracking-tight text-balance break-words">{name}</h1>
        <ClubMotto look={look} />
      </div>
      <Link
        href={settingsPath}
        aria-label="Club settings"
        title="Club settings"
        className="tap-target grid size-9 shrink-0 place-items-center self-start rounded-full border border-line bg-surface text-ink-muted hover:border-line-strong hover:text-ink"
      >
        <GearIcon size={18} />
      </Link>
    </header>
  );
}

/** The top shelf: the book the club finished last, large, others it read beside it and a keepsake at each end. Its favorite has a star. */
export function BookShelf({ look, last, others, favorite = null }: { look: RoomLook; last: SpaceBook | null; others: SpaceBook[]; favorite?: string | null }) {
  return (
    <RoomShelf look={look}>
      <RoomKeepsake keepsake={look.keepsakes[0]} />
      {last && <RoomBook book={last} large favorite={last.id === favorite} />}
      {others.map((book) => (
        <RoomBook key={book.id} book={book} favorite={book.id === favorite} />
      ))}
      {!last && others.length === 0 && <span aria-hidden className="room-book room-empty" />}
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

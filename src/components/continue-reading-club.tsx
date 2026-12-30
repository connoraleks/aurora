import Link from "next/link";
import { RaceTrack, type RacePerson } from "@/components/race-line";
import { type ClubCard, bookCardClubLine } from "@/domain/club-cards";
import { dayKey } from "@/domain/days";
import type { RaceRow } from "@/domain/race";
import { getBookPeople } from "@/lib/book-details";
import { getClubFinishBy, getClubRace } from "@/lib/data";

/**
 * The club that is reading the book on Home's Continue reading card: where everyone is, and the
 * day it is heading for. BookCardClub.swift in the iPhone app.
 */
export async function ContinueReadingClub({
  card,
  clubName,
  viewer,
  timeZone,
}: {
  card: ClubCard;
  clubName: string;
  viewer: RacePerson | null;
  timeZone: string;
}) {
  if (!card.clubBookId || !card.bookId) return null;
  // Without the places the line still says the reader's club is on this book.
  const [race, readers, finishBy] = await Promise.all([
    getClubRace(card.clubBookId).catch(() => []),
    getBookPeople(card.bookId).catch(() => []),
    // Only a club without a meeting goes by its finish date.
    card.meeting ? null : getClubFinishBy(card.clubBookId).catch(() => null),
  ]);
  const people = new Map<string, RacePerson>(
    readers.map((p) => [p.user_id, { id: p.user_id, username: p.username, display_name: p.display_name, avatar_url: p.avatar_url }]),
  );
  if (viewer) people.set(viewer.id, viewer);
  const line = bookCardClubLine({
    clubName,
    meetingAt: card.meeting?.startsAt ?? null,
    finishBy,
    today: dayKey(new Date(), timeZone),
    timeZone,
  });
  return <ClubOnBook clubId={card.clubId} line={line} race={race} people={people} viewerId={viewer?.id ?? null} />;
}

/** The faces with the line under them, as one link to the club. */
export function ClubOnBook({
  clubId,
  line,
  race,
  people,
  viewerId,
}: {
  clubId: string;
  line: string;
  race: RaceRow[];
  people: Map<string, RacePerson>;
  viewerId: string | null;
}) {
  return (
    // Above the link that covers the whole card, like its buttons.
    <Link
      href={`/clubs/${clubId}`}
      className="pointer-events-auto relative z-[2] flex min-h-11 flex-col justify-center rounded-lg text-ink-muted hover:text-ink"
    >
      {race.length > 1 && <RaceTrack rows={race} people={people} viewerId={viewerId} className="h-10" />}
      <span className="line-clamp-2 text-sm text-balance">{line}</span>
    </Link>
  );
}

/** Holds the club's room while it loads, so the card doesn't grow under the reader's finger. */
export function ContinueReadingClubLoading({ card }: { card: ClubCard }) {
  return <div className={card.readers > 1 ? "h-15" : "h-11"} aria-hidden />;
}

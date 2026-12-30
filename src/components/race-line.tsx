import type { CSSProperties } from "react";
import Link from "next/link";
import { PersonLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import { passedYou, raceLeft, raceSpots, type BoardRow, type RaceRow } from "@/domain/race";
import { percentText } from "@/domain/progress";
import { counted, firstName, formatCount, listed } from "@/domain/words";
import { cn } from "@/lib/cn";

export interface RacePerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

const PHOTO_ROOM = 38; // px from one photo's middle to the next: 28, its ring on both sides, and a sliver of line
const nameOf = (p: RacePerson | undefined) => (p ? firstName(p.display_name) : "Someone");

/**
 * The line itself, with everyone's photo at their place in the book. Your photo has an accent
 * ring; anyone reading right now has a green one. Positions only, no spoilers. Photos never cover
 * each other: people close together stand side by side (`raceLeft`). RaceTrack in the iPhone app.
 * `flag` puts the finish at the end, `filled` colors the line up to you, `plain` does neither.
 */
export function RaceTrack({
  rows,
  people,
  viewerId,
  readingIds,
  look = "plain",
  links = false,
  className = "h-11",
}: {
  rows: RaceRow[];
  people: Map<string, RacePerson>;
  viewerId: string | null;
  readingIds?: Set<string>;
  look?: "flag" | "filled" | "plain";
  /** Each photo opens that person. Off where the line stands inside a link of its own. */
  links?: boolean;
  /** Its height. */
  className?: string;
}) {
  const spots = raceSpots(rows, viewerId);
  const flag = look === "flag";
  const mine = look === "filled" ? spots.find((s) => s.user_ids[0] === viewerId)?.position : undefined;

  return (
    <div
      className={cn("relative ml-4", flag ? "mr-10" : "mr-4", className)}
      // Only a club too big for the width squeezes them closer than a photo.
      style={{ "--race-gap": `min(${PHOTO_ROOM}px, 100% / ${Math.max(1, spots.length - 1)})` } as CSSProperties}
      // A group, not an image: each photo inside is a link to that member, named with their place.
      // Without the links they are part of the link around them, which says who is where itself.
      {...(links && { role: "group", "aria-label": "Everyone's place in the book" })}
    >
      {/* A photo is 28px tall and sits 6px up, so its middle is 20px up. The line and the flag share it. */}
      <div className={cn("absolute bottom-[17px] h-1.5 rounded-full bg-surface-sunken", flag ? "inset-x-0" : "-inset-x-4")} />
      {mine ? <div className="absolute bottom-[17px] -left-4 h-1.5 rounded-full bg-accent" style={{ width: `calc(${mine}% + 1rem)` }} /> : null}
      {flag && (
        <span className="absolute -right-10 bottom-2 text-base leading-6" aria-hidden>
          🏁
        </span>
      )}
      {spots.map((spot, i) => {
        const [id] = spot.user_ids;
        const person = people.get(id);
        const me = id === viewerId;
        const at = spot.position >= 100 ? "finished" : percentText(spot.position);
        const names = listed(spot.user_ids.map((u) => people.get(u)?.display_name ?? "Member"));
        const more = spot.user_ids.length > 1;
        const photo = (
          <span
            className={cn(
              "inline-flex rounded-full ring-offset-2 ring-offset-bg",
              me ? "ring-2 ring-accent" : !more && readingIds?.has(id) ? "ring-2 ring-success" : "ring-1 ring-line-strong",
            )}
          >
            {more ? (
              <span className="grid size-7 place-items-center rounded-full bg-surface-raised text-xs font-semibold text-ink">
                <span aria-hidden>+{formatCount(spot.user_ids.length)}</span>
                <span className="sr-only">{names}</span>
              </span>
            ) : (
              <Avatar name={names} src={person?.avatar_url} size="sm" />
            )}
          </span>
        );
        return (
          <span
            key={id}
            className="absolute bottom-1.5 -translate-x-1/2"
            style={{ left: raceLeft(spots, i, "var(--race-gap)"), zIndex: me ? spots.length + 1 : spots.length - i }}
            title={`${names} · ${at}`}
          >
            {/* The photo carries the name; the place follows it for screen readers. */}
            {links && person && !more ? (
              <Link href={`/people/${person.username}`} className="inline-flex rounded-full">
                {photo}
                <span className="sr-only">, {at}</span>
              </Link>
            ) : (
              <>
                {photo}
                <span className="sr-only">, {at}</span>
              </>
            )}
          </span>
        );
      })}
    </div>
  );
}

/**
 * The club's current read as one line, and who passed you on it this week. `filled` colors the
 * line up to you and leaves the flag off: the club's room, where it stands right under the book.
 */
export function RaceLine({
  rows,
  people,
  viewerId,
  readingIds,
  filled = false,
}: {
  rows: RaceRow[];
  people: Map<string, RacePerson>;
  viewerId: string | null;
  readingIds: Set<string>;
  filled?: boolean;
}) {
  if (rows.length === 0) return null;
  const passed = passedYou(rows, viewerId);

  return (
    <div className="flex flex-col gap-3">
      <RaceTrack rows={rows} people={people} viewerId={viewerId} readingIds={readingIds} look={filled ? "filled" : "flag"} links />
      {passed.length > 0 && (
        <p className="text-sm text-ink-muted">
          <span aria-hidden>🏃 </span>
          {passed.length === 1
            ? `${nameOf(people.get(passed[0]))} passed you this week.`
            : `${nameOf(people.get(passed[0]))} and ${counted(passed.length - 1, "other")} passed you this week.`}
        </p>
      )}
    </div>
  );
}

/** Days read this week, current streak and books this year, best first. */
export function Leaderboard({ rows, people, viewerId }: { rows: BoardRow[]; people: Map<string, RacePerson>; viewerId: string | null }) {
  if (rows.length === 0) return <p className="text-sm text-ink-muted">Nobody has logged any reading yet.</p>;
  return (
    <table className="w-full text-sm">
      <thead>
        <tr className="text-left text-xs text-ink-faint">
          <th className="pb-2 font-medium">Reader</th>
          <th className="pb-2 text-right font-medium" title="Days read in the last 7">
            Days
          </th>
          <th className="pb-2 text-right font-medium" title="Current streak">
            Streak
          </th>
          <th className="pb-2 text-right font-medium" title="Books finished this year">
            Books
          </th>
        </tr>
      </thead>
      <tbody className="divide-y divide-line">
        {rows.map((r, i) => {
          const person = people.get(r.user_id);
          return (
            <tr key={r.user_id} className={cn(r.user_id === viewerId && "font-semibold text-ink")}>
              <td className="py-2">
                <span className="flex items-center gap-2">
                  <span className="w-4 text-xs text-ink-faint tabular-nums">{i + 1}</span>
                  <PersonLink username={person?.username} className="flex min-w-0 items-center gap-2">
                    <Avatar name={person?.display_name ?? "Member"} src={person?.avatar_url} size="sm" />
                    <span className="truncate">{r.user_id === viewerId ? "You" : nameOf(person)}</span>
                  </PersonLink>
                </span>
              </td>
              <td className="py-2 text-right tabular-nums">{r.days_this_week}/7</td>
              <td className="py-2 text-right tabular-nums">{r.streak > 0 ? `🔥 ${r.streak}` : "–"}</td>
              <td className="py-2 text-right tabular-nums">{r.books_this_year}</td>
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

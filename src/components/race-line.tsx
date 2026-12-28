import Link from "next/link";
import { PersonLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import { passedYou, raceMarkers, type BoardRow, type RaceRow } from "@/domain/race";
import { percentText } from "@/domain/progress";
import { counted, firstName } from "@/domain/words";
import { cn } from "@/lib/cn";

export interface RacePerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

const STACK_STEP = 30; // px between stacked photos
const nameOf = (p: RacePerson | undefined) => (p ? firstName(p.display_name) : "Someone");

/**
 * The club's current read as one line, with everyone's photo at their place. Your photo has
 * an accent ring; anyone reading right now has a green one. Positions only, no spoilers.
 * `filled` colors the line up to you and leaves the flag off: the club's room, where it stands
 * right under the book.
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
  const markers = raceMarkers(rows);
  const tallest = Math.max(0, ...markers.map((m) => m.stack));
  const passed = passedYou(rows, viewerId);
  const mine = filled ? markers.find((m) => m.user_id === viewerId)?.position : undefined;

  return (
    <div className="flex flex-col gap-3">
      <div
        className={cn("relative ml-4", filled ? "mr-4" : "mr-8")}
        style={{ height: 44 + tallest * STACK_STEP }}
        // A group, not an image: each photo inside is a link to that member, named with their place.
        role="group"
        aria-label="Everyone's place in the book"
      >
        {/* A photo is 28px tall and sits 6px up, so its middle is 20px up. The line and the flag share it. */}
        <div className={cn("absolute bottom-[17px] h-1.5 rounded-full bg-surface-sunken", filled ? "-inset-x-4" : "inset-x-0")} />
        {mine ? <div className="absolute bottom-[17px] -left-4 h-1.5 rounded-full bg-accent" style={{ width: `calc(${mine}% + 1rem)` }} /> : null}
        {!filled && (
          <span className="absolute -right-8 bottom-2 text-base leading-6" aria-hidden>
            🏁
          </span>
        )}
        {markers.map((m) => {
          const person = people.get(m.user_id);
          const me = m.user_id === viewerId;
          const reading = readingIds.has(m.user_id);
          const at = m.position >= 100 ? "finished" : percentText(m.position);
          const photo = (
            <span
              className={cn(
                "inline-flex rounded-full ring-offset-2 ring-offset-bg",
                me ? "ring-2 ring-accent" : reading ? "ring-2 ring-success" : "ring-1 ring-line-strong",
              )}
            >
              <Avatar name={person?.display_name ?? "Member"} src={person?.avatar_url} size="sm" />
            </span>
          );
          return (
            <span
              key={m.user_id}
              className="absolute -translate-x-1/2"
              style={{ left: `${m.position}%`, bottom: 6 + m.stack * STACK_STEP, zIndex: me ? 10 : 5 - m.stack }}
              title={`${person?.display_name ?? "Member"} · ${at}`}
            >
              {/* The photo carries the name; the place follows it for screen readers. */}
              {person ? (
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

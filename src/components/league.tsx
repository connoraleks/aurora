import Link from "next/link";
import { cancelDuelAction, respondDuelAction, setLeagueJoinedAction } from "@/app/(app)/friends/league/actions";
import { AchievementStamp } from "@/components/achievement-stamp";
import { PersonLink, PersonPhotoLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { ProgressBar } from "@/components/ui/progress";
import {
  describeDuel,
  duelScore,
  duelTitle,
  leagueDetail,
  ordinal,
  podium,
  questFraction,
  questProgress,
  questTitle,
  sealGlyph,
  sealLabel,
  weekLabel,
  type QuestRow,
} from "@/domain/competition";
import type { Duel, League } from "@/lib/competition";
import { cn } from "@/lib/cn";

const first = (name: string) => name.split(" ")[0];

/** One button that joins or leaves the league. */
export function LeagueJoinButton({ joined, size = "md" }: { joined: boolean; size?: "sm" | "md" }) {
  return (
    <form action={setLeagueJoinedAction}>
      <input type="hidden" name="joined" value={joined ? "false" : "true"} />
      <Button type="submit" size={size} variant={joined ? "ghost" : "primary"} edge={joined ? "start" : undefined}>
        {joined ? "Leave the league" : "Join the league"}
      </Button>
    </form>
  );
}

type Row = League["rows"][number];

function Ranking({
  title,
  rows,
  viewerId,
  rank,
  value,
  detail,
}: {
  title: string;
  rows: Row[];
  viewerId: string | null;
  rank: (row: Row) => number;
  value: (row: Row) => string;
  detail?: (row: Row) => string;
}) {
  return (
    <div className="flex min-w-0 flex-col gap-2">
      <h3 className="text-xs font-semibold tracking-wide text-ink-muted uppercase">{title}</h3>
      <ol className="flex flex-col divide-y divide-line">
        {rows.map((r) => {
          const me = r.user_id === viewerId;
          return (
            <li key={r.user_id} className={cn("flex items-center gap-3 py-2.5 text-sm", me && "font-semibold text-ink")}>
              <span className="w-5 shrink-0 text-xs text-ink-faint tabular-nums">{rank(r)}</span>
              <PersonPhotoLink person={r.person} name={r.person.display_name} className="self-center" />
              <span className="flex min-w-0 flex-1 flex-col">
                <Link href={`/people/${r.person.username}`} className="truncate hover:text-accent">
                  {me ? "You" : first(r.person.display_name)}
                </Link>
                {detail && <span className="truncate text-xs font-normal text-ink-faint">{detail(r)}</span>}
              </span>
              <span className="shrink-0 tabular-nums">{value(r)}</span>
            </li>
          );
        })}
      </ol>
    </div>
  );
}

/** The week's two rankings side by side: points (pages plus finishes) and days read. */
export function LeagueBoard({ league, viewerId }: { league: League; viewerId: string | null }) {
  const byDays = [...league.rows].sort((a, b) => a.days_rank - b.days_rank || b.pages - a.pages);
  return (
    <div className="grid grid-cols-1 gap-6 min-[600px]:grid-cols-2">
      <Ranking
        title="Points"
        rows={league.rows}
        viewerId={viewerId}
        rank={(r) => r.rank}
        value={(r) => r.points.toLocaleString("en-US")}
        detail={leagueDetail}
      />
      <Ranking
        title="Days read"
        rows={byDays}
        viewerId={viewerId}
        rank={(r) => r.days_rank}
        value={(r) => `${r.days}/7`}
      />
    </div>
  );
}

const MEDALS = ["🥇", "🥈", "🥉"];

/** Last week's top three, for Home on Mondays and the top of last week's board. */
export function Podium({ league, viewerId }: { league: League; viewerId: string | null }) {
  const top = podium(league.rows);
  if (top.length === 0 || !league.weekStart) return null;
  const mine = league.rows.find((r) => r.user_id === viewerId);
  return (
    <div className="flex flex-col gap-3">
      <ol className="flex flex-wrap gap-x-5 gap-y-2">
        {top.map((r) => (
          <li key={r.user_id} className="flex items-center gap-2 text-sm">
            <span aria-hidden>{MEDALS[r.rank - 1]}</span>
            <PersonLink username={r.person.username} className="flex items-center gap-2">
              <Avatar name={r.person.display_name} src={r.person.avatar_url} size="sm" />
              <span className={cn(r.user_id === viewerId && "font-semibold")}>
                {r.user_id === viewerId ? "You" : first(r.person.display_name)}
              </span>
            </PersonLink>
            <span className="text-ink-faint tabular-nums">{r.points.toLocaleString("en-US")}</span>
          </li>
        ))}
      </ol>
      {mine && mine.rank > 3 && (
        <p className="text-sm text-ink-muted">
          You came {ordinal(mine.rank)} with {mine.points.toLocaleString("en-US")} points.
        </p>
      )}
      <p className="text-xs text-ink-faint">Week of {weekLabel(league.weekStart)}</p>
    </div>
  );
}

function DuelButton({
  duelId,
  accept,
  label,
  variant,
  edge,
}: {
  duelId: string;
  accept?: boolean;
  label: string;
  variant: "primary" | "ghost";
  edge?: "start" | "end";
}) {
  return (
    <form action={accept === undefined ? cancelDuelAction : respondDuelAction}>
      <input type="hidden" name="duelId" value={duelId} />
      {accept !== undefined && <input type="hidden" name="accept" value={String(accept)} />}
      <Button type="submit" size="sm" variant={variant} edge={edge}>
        {label}
      </Button>
    </form>
  );
}

/** One duel from the viewer's side: who, what, the score so far and what they can do. */
export function DuelCard({ duel, viewerId }: { duel: Duel; viewerId: string }) {
  const other = duel.challenger_id === viewerId ? duel.opponent : duel.challenger;
  const view = describeDuel(duel, viewerId, first(other.display_name));
  const total = duel.metric === "finish" ? 100 : Math.max(view.mine, view.theirs ?? 0, 1);
  return (
    <li className="flex flex-col gap-3 py-4">
      <div className="flex items-start gap-3">
        <Avatar name={other.display_name} src={other.avatar_url} size="md" />
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="text-sm font-semibold text-ink">
            {duelTitle(duel, duel.book?.title)}{" "}
            <span className="font-normal text-ink-muted">
              with{" "}
              <Link href={`/people/${other.username}`} className="hover:text-accent">
                {first(other.display_name)}
              </Link>
            </span>
          </span>
          <span className={cn("text-sm", view.outcome === "won" ? "text-success" : "text-ink-muted")}>{view.line}</span>
        </div>
        {duel.status === "finished" && view.outcome === "won" && <span aria-hidden>🏆</span>}
      </div>
      {duel.status !== "pending" && (
        <dl className="grid grid-cols-[4.5rem_1fr_auto] items-center gap-x-3 gap-y-2 text-sm">
          <dt className="truncate font-medium">You</dt>
          <dd className="contents">
            <ProgressBar value={(view.mine / total) * 100} label="Your score" />
            <span className="text-right text-xs text-ink-muted tabular-nums">{duelScore(duel.metric, view.mine)}</span>
          </dd>
          <dt className="truncate">{first(other.display_name)}</dt>
          <dd className="contents">
            {view.theirs === null ? <span /> : <ProgressBar value={(view.theirs / total) * 100} label={`${first(other.display_name)}'s score`} />}
            <span className="text-right text-xs text-ink-muted tabular-nums">{duelScore(duel.metric, view.theirs)}</span>
          </dd>
        </dl>
      )}
      {duel.status === "pending" && !view.iChallenged && (
        <div className="flex gap-2">
          <DuelButton duelId={duel.id} accept label="Accept" variant="primary" />
          <DuelButton duelId={duel.id} accept={false} label="Not now" variant="ghost" />
        </div>
      )}
      {duel.status === "pending" && view.iChallenged && (
        <div className="flex">
          <DuelButton duelId={duel.id} label="Take it back" variant="ghost" edge="start" />
        </div>
      )}
      {duel.status === "active" && duel.metric === "finish" && (
        <div className="flex flex-wrap items-center gap-2">
          {duel.book && (
            <Link href={`/books/${duel.book.id}`} className="text-sm font-semibold text-accent hover:underline">
              Open the book
            </Link>
          )}
          <DuelButton duelId={duel.id} label="Call it off" variant="ghost" />
        </div>
      )}
    </li>
  );
}

/** A club's running quests as progress bars. Nothing when there are none. */
export function ClubQuestBars({ quests }: { quests: QuestRow[] }) {
  const open = quests.filter((q) => !q.completed_at);
  if (open.length === 0) return null;
  return (
    <div className="flex flex-col gap-3">
      <h3 className="text-sm font-semibold text-ink-muted">Club quests</h3>
      <ul className="flex flex-col gap-4">
        {open.map((q) => (
          <li key={q.id} className="flex flex-col gap-1.5">
            <span className="text-sm font-medium text-ink">{questTitle(q)}</span>
            <ProgressBar value={questFraction(q) * 100} label={questTitle(q)} />
            <span className="flex justify-between gap-3 text-xs text-ink-faint">
              <span>{questProgress(q)}</span>
              {q.kind === "pages" && q.my_pages !== null && q.my_pages > 0 && (
                <span>{q.my_pages.toLocaleString("en-US")} from you</span>
              )}
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

/** Seals for the quests a club has completed, newest first. */
export function ClubSeals({ quests }: { quests: QuestRow[] }) {
  const seals = quests.filter((q) => q.completed_at);
  if (seals.length === 0) return null;
  return (
    <ul aria-label="Club seals" className="-mt-4 flex flex-wrap items-center gap-2">
      {seals.slice(0, 8).map((q) => (
        <li key={q.id} title={sealLabel(q)}>
          <AchievementStamp glyph={sealGlyph(q.kind)} tone="gold" size={36} label={sealLabel(q)} />
        </li>
      ))}
      <li className="text-sm text-ink-muted">
        {seals.length === 1 ? sealLabel(seals[0]) : `${seals.length} quests completed, latest: ${sealLabel(seals[0])}`}
      </li>
    </ul>
  );
}

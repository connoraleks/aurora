import Link from "next/link";
import { AchievementStamp } from "@/components/achievement-stamp";
import { PersonLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { Forward } from "@/components/ui/menu-icons";
import { clubGoalPath, clubGoalProgress } from "@/domain/club-goals";
import { ROOM_MEMBER_ROWS, ROOM_TROPHIES, nextTrophy } from "@/domain/club-room";
import { questTitle, sealGlyph, sealLabel, type QuestRow } from "@/domain/competition";
import { counted, formatCount } from "@/domain/words";
import type { ClubGoal } from "@/lib/club-goals";
import type { RoomMember } from "@/components/club-room";

// ---------------------------------------------------------------------------
// Ways into the club
// ---------------------------------------------------------------------------

const ROW_ICONS = {
  reports: <path d="M6 20.5v-16M6 5h11.5l-2.3 4.2 2.3 4.3H6" />,
  leaderboard: <path d="M8 4.5h8v5a4 4 0 0 1-8 0zM8 6H4.8c0 3 1.2 4.6 3.4 4.8M16 6h3.2c0 3-1.2 4.6-3.4 4.8M12 13.5v3M8.5 19.5h7M9.5 19.5c0-2 1-3 2.5-3s2.5 1 2.5 3" />,
  chat: <path d="M4 6.5A2.5 2.5 0 0 1 6.5 4h11A2.5 2.5 0 0 1 20 6.5v7a2.5 2.5 0 0 1-2.5 2.5H11l-4.5 4v-4A2.5 2.5 0 0 1 4 13.5zM8.5 8.7h7M8.5 11.8h4.5" />,
  vote: <path d="M4 14.5h16v5H4zM6.5 14.5 7 12M17.5 14.5 17 12M8 4.5h8v10H8zM10.2 9.2l1.4 1.4 2.5-2.7" />,
  library: <path d="M5 4.5h3.5v15H5zM8.5 4.5H12v15H8.5zM13.3 5.6l3.4-.9 3.7 14-3.4.9zM5 8h3.5M8.5 16H12" />,
  meetings: <path d="M6.5 5.5h11A2.5 2.5 0 0 1 20 8v9.5a2.5 2.5 0 0 1-2.5 2.5h-11A2.5 2.5 0 0 1 4 17.5V8a2.5 2.5 0 0 1 2.5-2.5zM4 10h16M8.5 3.5v4M15.5 3.5v4" />,
  wishlists: <path d="M12 19.5s-7-4.2-7-9.3A3.9 3.9 0 0 1 12 7.9a3.9 3.9 0 0 1 7 2.3c0 5.1-7 9.3-7 9.3z" />,
  polls: <path d="M5 19.5V12M12 19.5V4.5M19 19.5V9" />,
  books: <path d="M12 6.5C10 5 7.3 4.5 4 4.5v13c3.3 0 6 .5 8 2 2-1.5 4.7-2 8-2v-13c-3.3 0-6 .5-8 2zM12 6.5v13" />,
};

export interface ClubRow {
  href: string;
  title: string;
  status: string;
  icon?: keyof typeof ROW_ICONS;
  /** What waits there: a count, or words, with what a screen reader hears where the count alone says too little. */
  badge?: { text: string; label?: string } | null;
}

/** A line of a card that leads somewhere, across the card's whole width. */
export function RoomRow({ href, title, status, icon, badge }: ClubRow) {
  return (
    <Link href={href} className="flex min-h-14 items-center gap-3.5 px-card py-3 hover:bg-surface-sunken focus-visible:-outline-offset-2">
      {icon && (
        <svg aria-hidden viewBox="0 0 24 24" className="size-6 shrink-0 text-accent" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
          {ROW_ICONS[icon]}
        </svg>
      )}
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="text-sm font-semibold text-ink">{title}</span>
        <span className="truncate text-xs text-ink-muted">{status}</span>
      </span>
      {badge && (
        <span className="shrink-0 rounded-full bg-accent px-2 py-0.5 text-[11px] font-semibold text-accent-ink tabular-nums">
          <span aria-hidden={badge.label ? true : undefined}>{badge.text}</span>
          {badge.label && <span className="sr-only">{badge.label}</span>}
        </span>
      )}
      <Forward />
    </Link>
  );
}

/** Pages of the club in one card, each with where it stands and what waits for you there. */
export function RoomRows({ label, rows }: { label: string; rows: ClubRow[] }) {
  return (
    <nav aria-label={label} className="glass overflow-hidden rounded-2xl">
      <ul className="divide-y divide-line">
        {rows.map((row) => (
          <li key={row.href}>
            <RoomRow {...row} />
          </li>
        ))}
      </ul>
    </nav>
  );
}

// ---------------------------------------------------------------------------
// Members
// ---------------------------------------------------------------------------

export interface MemberRow extends RoomMember {
  line: string;
  badge: string | null;
}

/** Who is in the club and where they are in its book, under what the club says about itself. */
export function RoomMembers({ members, about, peoplePath, canInvite }: { members: MemberRow[]; about: string | null; peoplePath: string; canInvite: boolean }) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>
          <Link href={peoplePath} className="tap-target inline-flex items-center gap-1 hover:text-accent">
            {counted(members.length, "member")}
            <Forward />
          </Link>
        </CardTitle>
        {canInvite && (
          <ButtonLink href={`${peoplePath}#invite`} size="sm" variant="secondary">
            Invite
          </ButtonLink>
        )}
      </CardHeader>
      <CardBody className="flex flex-col gap-3">
        {about && <p className="text-sm whitespace-pre-line text-ink-muted">{about}</p>}
        <ul className="flex flex-col gap-3">
          {members.slice(0, ROOM_MEMBER_ROWS).map((m) => (
            <li key={m.id} className="flex items-center gap-3">
              <PersonLink username={m.username} className="flex min-h-11 min-w-0 flex-1 items-center gap-3">
                {/* The name beside it says who. */}
                <span aria-hidden className="shrink-0">
                  <Avatar name={m.name} src={m.avatar_url} className="size-10.5!" />
                </span>
                <span className="flex min-w-0 flex-col">
                  <span className="truncate text-[15px] font-semibold">{m.name}</span>
                  <span className="truncate text-xs text-ink-muted">{m.line}</span>
                </span>
              </PersonLink>
              {m.badge && <Badge className="shrink-0 border-line-strong bg-transparent!">{m.badge}</Badge>}
            </li>
          ))}
        </ul>
        {members.length > ROOM_MEMBER_ROWS && (
          <Link href={peoplePath} className="tap-target self-start text-sm font-medium text-accent hover:underline">
            All {formatCount(members.length)} members
          </Link>
        )}
      </CardBody>
    </Card>
  );
}

// ---------------------------------------------------------------------------
// Trophies
// ---------------------------------------------------------------------------

/** The seals the club has earned, the ones it is working on faded beside them, and its goal for the year. */
export function RoomTrophies({ quests, goal, clubId }: { quests: QuestRow[]; goal: ClubGoal | null; clubId: string }) {
  const earned = quests.filter((q) => q.completed_at);
  const open = quests.filter((q) => !q.completed_at);
  const shownGoal = goal && (goal.target || goal.can_edit) ? goal : null;
  if (quests.length === 0 && !shownGoal) return null;
  const next = nextTrophy(open);
  return (
    <Card className="overflow-hidden">
      <CardHeader>
        <CardTitle>Trophies</CardTitle>
        {quests.length > 0 && <span className="text-sm text-ink-muted">{formatCount(earned.length)} earned</span>}
      </CardHeader>
      {quests.length > 0 && (
        <CardBody className="flex flex-col gap-3">
          <ul className="flex flex-wrap items-center gap-3">
            {earned.slice(0, ROOM_TROPHIES).map((q) => (
              <li key={q.id} title={sealLabel(q)}>
                <AchievementStamp glyph={sealGlyph(q.kind)} tone="gold" size={54} label={sealLabel(q)} />
              </li>
            ))}
            {open.slice(0, Math.max(1, ROOM_TROPHIES - earned.length)).map((q) => (
              <li key={q.id} title={questTitle(q)}>
                <AchievementStamp glyph={sealGlyph(q.kind)} tone="locked" size={54} label={`Not yet: ${questTitle(q)}`} />
              </li>
            ))}
          </ul>
          {next && <p className="text-sm text-ink-muted">{next}</p>}
        </CardBody>
      )}
      {shownGoal && (
        <div className={quests.length > 0 ? "border-t border-line" : "mt-3 border-t border-line"}>
          <RoomRow
            href={clubGoalPath(clubId)}
            title={`${shownGoal.year} club goal`}
            status={shownGoal.kind && shownGoal.target ? clubGoalProgress({ kind: shownGoal.kind, target: shownGoal.target, progress: shownGoal.progress }) : "Set one"}
          />
        </div>
      )}
    </Card>
  );
}


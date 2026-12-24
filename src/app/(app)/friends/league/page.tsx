import type { Metadata } from "next";
import Link from "next/link";
import { ClubQuestBars, DuelCard, LeagueBoard, LeagueJoinButton, Podium } from "@/components/league";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { LEAGUE_RULES, weekLabel } from "@/domain/competition";
import { getClubQuests, getLeague, getMyDuels } from "@/lib/competition";
import { getFriendsOverview, getMyClubs, getMyShelf } from "@/lib/data";
import { markSeen } from "@/lib/notifications";
import { getViewer } from "@/lib/supabase/server";
import { DuelForm } from "./duel-form";

export const metadata: Metadata = { title: "League and duels" };

export default async function LeaguePage({ searchParams }: PageProps<"/friends/league">) {
  const params = await searchParams;
  const lastWeek = params.week === "last";
  const challenge = typeof params.challenge === "string" ? params.challenge : undefined;
  const seen = markSeen({ friends: true });
  const [viewer, league, duels, overview, shelf, clubs] = await Promise.all([
    getViewer(),
    getLeague(lastWeek ? 1 : 0),
    getMyDuels(),
    getFriendsOverview(),
    getMyShelf(),
    getMyClubs(),
  ]);
  const quests = await Promise.all(clubs.map(async (club) => ({ club, quests: (await getClubQuests(club.id)).filter((q) => !q.completed_at) })));
  const viewerId = viewer?.id ?? "";
  const invitations = duels.filter((d) => d.status === "pending" && d.opponent_id === viewerId);
  const running = duels.filter((d) => d.status === "active" || (d.status === "pending" && d.challenger_id === viewerId));
  const results = duels.filter((d) => d.status === "finished");
  const raceBooks = shelf.filter((e) => e.status === "reading" || e.status === "want_to_read").map((e) => ({ id: e.book.id, title: e.book.title }));
  const alone = league.joined && league.rows.length <= 1;

  await seen;
  return (
    <>
      <PageHeader
        back={{ href: "/friends", label: "Friends" }}
        title="League and duels"
        description="Friendly competition, scored in pages read, so paper, ebooks and audiobooks all count the same."
      />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[2fr_1fr]">
        <div className="flex flex-col gap-6">
          <Card>
            <CardHeader>
              <div className="flex flex-col gap-1">
                <CardTitle>{lastWeek ? "Last week" : "This week's league"}</CardTitle>
                {league.weekStart && <span className="text-sm text-ink-faint">{weekLabel(league.weekStart)}</span>}
              </div>
              {league.joined && (
                <ButtonLink href={lastWeek ? "/friends/league" : "/friends/league?week=last"} variant="ghost" edge="end" size="sm">
                  {lastWeek ? "This week" : "Last week"}
                </ButtonLink>
              )}
            </CardHeader>
            <CardBody className="flex flex-col gap-5">
              {!league.joined ? (
                <EmptyState title="A weekly league with your friends" action={<LeagueJoinButton joined={false} />}>
                  Join to see how your week compares with friends who have joined too. They see your pages, days read and
                  finishes for the week, and nothing else.
                </EmptyState>
              ) : (
                <>
                  {lastWeek && <Podium league={league} viewerId={viewerId} />}
                  <LeagueBoard league={league} viewerId={viewerId} />
                  {alone && (
                    <p className="text-sm text-ink-muted">
                      Just you so far. Friends join from this page or from Settings, and show up here as soon as they do.
                    </p>
                  )}
                  <p className="text-xs text-ink-faint">{LEAGUE_RULES}</p>
                  <div className="flex">
                    <LeagueJoinButton joined size="sm" />
                  </div>
                </>
              )}
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Duels</CardTitle>
            </CardHeader>
            <CardBody className="pt-1">
              {duels.length === 0 ? (
                <EmptyState title="No duels yet">Challenge a friend to a week of reading, or race them through a book.</EmptyState>
              ) : (
                <div className="flex flex-col gap-4">
                  {[
                    { title: "Invitations", list: invitations },
                    { title: "Running", list: running },
                    { title: "Recent results", list: results },
                  ].map(
                    (group) =>
                      group.list.length > 0 && (
                        <section key={group.title} className="flex flex-col">
                          <h3 className="text-xs font-semibold tracking-wide text-ink-muted uppercase">{group.title}</h3>
                          <ul className="flex flex-col divide-y divide-line">
                            {group.list.map((d) => (
                              <DuelCard key={d.id} duel={d} viewerId={viewerId} />
                            ))}
                          </ul>
                        </section>
                      ),
                  )}
                </div>
              )}
            </CardBody>
          </Card>
        </div>

        <div className="flex flex-col gap-6">
          <Card id="challenge" className="scroll-mt-24">
            <CardHeader>
              <CardTitle>Challenge a friend</CardTitle>
            </CardHeader>
            <CardBody>
              <DuelForm friends={overview.friends.map((f) => ({ id: f.id, display_name: f.display_name }))} books={raceBooks} challenge={challenge} />
            </CardBody>
          </Card>

          {quests.some((q) => q.quests.length > 0) && (
            <Card>
              <CardHeader>
                <CardTitle>Your clubs&apos; quests</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-6">
                {quests
                  .filter((q) => q.quests.length > 0)
                  .map(({ club, quests: open }) => (
                    <div key={club.id} className="flex flex-col gap-2">
                      <Link href={`/clubs/${club.id}`} className="font-medium hover:text-accent">
                        {club.name}
                      </Link>
                      <ClubQuestBars quests={open} />
                    </div>
                  ))}
              </CardBody>
            </Card>
          )}
        </div>
      </div>
    </>
  );
}

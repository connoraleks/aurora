import type { Metadata } from "next";
import Link from "next/link";
import { CheerButtons } from "@/components/cheer-buttons";
import { PersonRow } from "@/components/person-row";
import { ReadingNowStrip } from "@/components/reading-now";
import { BookCover } from "@/components/ui/book-cover";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { PageHeader } from "@/components/ui/page-header";
import { SocialTabs } from "@/components/social-tabs";
import { AchievementFeedRow } from "@/components/achievement-feed-item";
import { ordinal } from "@/domain/competition";
import { gainLabel, quoteFeedVerb } from "@/domain/friend-feed";
import { getLeague, getMyDuels } from "@/lib/competition";
import { getAchievementFeed, getFriendActivity, getFriendsOverview, getReadingNow, searchPeople } from "@/lib/data";
import { markSeen } from "@/lib/notifications";
import { getQuoteFeed } from "@/lib/quotes";
import { getViewer } from "@/lib/supabase/server";
import { blockAction, respondFriendAction, sendFriendRequestAction } from "./actions";
import { NoResultsSignal } from "@/components/usage-stats";

export const metadata: Metadata = { title: "Friends" };

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric" });

function FriendshipButton({ id, op, label, variant = "ghost" }: { id: string; op: "accept" | "remove"; label: string; variant?: "ghost" | "primary" }) {
  return (
    <form action={respondFriendAction}>
      <input type="hidden" name="friendshipId" value={id} />
      <input type="hidden" name="op" value={op} />
      <Button type="submit" size="sm" variant={variant}>
        {label}
      </Button>
    </form>
  );
}

export default async function FriendsPage({ searchParams }: PageProps<"/friends">) {
  const { q } = await searchParams;
  const query = typeof q === "string" ? q : "";
  const seen = markSeen({ friends: true });
  const [overview, results, viewer] = await Promise.all([getFriendsOverview(), searchPeople(query), getViewer()]);
  const friendIds = overview.friends.map((f) => f.id);
  const [activity, readingNow, achievements, quotes, league, duels] = await Promise.all([
    getFriendActivity(friendIds),
    getReadingNow(friendIds),
    getAchievementFeed(friendIds),
    getQuoteFeed(friendIds),
    getLeague(),
    getMyDuels(),
  ]);
  const myLeague = league.rows.find((r) => r.user_id === viewer?.id);
  const duelInvites = duels.filter((d) => d.status === "pending" && d.opponent_id === viewer?.id).length;
  const duelsRunning = duels.filter((d) => d.status === "active").length;
  // Progress, new achievements and saved quotes in one timeline, newest first.
  const feed = [
    ...activity.map((a) => ({ kind: "progress" as const, at: a.created_at, a })),
    ...achievements.map((item) => ({ kind: "achievement" as const, at: item.earned_at, item })),
    ...quotes.map((q) => ({ kind: "quotes" as const, at: q.created_at, q })),
  ].sort((x, y) => y.at.localeCompare(x.at));
  const readingIds = new Set(readingNow.map((r) => r.user.id));
  const known = new Set([...overview.friends, ...overview.incoming, ...overview.outgoing].map((p) => p.id));

  await seen;
  return (
    <>
      <SocialTabs active="friends" />
      <PageHeader eyebrow="Friends" title="Your reading friends" description="Friends see your library and progress, even outside a club." />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[2fr_1fr]">
        <div className="flex flex-col gap-6">
          <ReadingNowStrip rows={readingNow} />
          {overview.incoming.length > 0 && (
            <Card>
              <CardHeader>
                <CardTitle>Requests</CardTitle>
              </CardHeader>
              <CardBody className="pt-1">
                <ul className="flex flex-col divide-y divide-line">
                  {overview.incoming.map((p) => (
                    <PersonRow key={p.id} person={p}>
                      <FriendshipButton id={p.friendshipId} op="accept" label="Accept" variant="primary" />
                      <FriendshipButton id={p.friendshipId} op="remove" label="Decline" />
                    </PersonRow>
                  ))}
                </ul>
              </CardBody>
            </Card>
          )}

          <Card>
            <CardHeader>
              <CardTitle>What friends are reading</CardTitle>
            </CardHeader>
            <CardBody className="pt-1">
              {feed.length === 0 ? (
                <EmptyState title="Quiet for now">When friends log progress or save a quote, it shows up here.</EmptyState>
              ) : (
                <ul className="flex flex-col divide-y divide-line">
                  {feed.map((entry) => {
                    if (entry.kind === "achievement") {
                      return (
                        <AchievementFeedRow
                          key={`a${entry.item.id}`}
                          item={entry.item}
                          viewerId={viewer?.id ?? null}
                          time={when.format(new Date(entry.item.earned_at))}
                        />
                      );
                    }
                    if (entry.kind === "quotes") {
                      const q = entry.q;
                      return (
                        <li key={`q${q.id}`} className="flex items-start gap-3 py-3 text-sm">
                          <BookCover title={q.book.title} authors={q.book.authors} src={q.book.cover_url} className="w-8" />
                          <span className="min-w-0 flex-1">
                            <Link href={`/people/${q.user.username}`} className="font-medium hover:text-accent">
                              {q.user.display_name}
                            </Link>{" "}
                            {quoteFeedVerb(q.count)}{" "}
                            <Link href={`/books/${q.book.id}#quotes`} className="font-medium hover:text-accent">
                              {q.book.title}
                            </Link>
                          </span>
                          <time dateTime={q.created_at} className="shrink-0 text-xs text-ink-faint">
                            {when.format(new Date(q.created_at))}
                          </time>
                        </li>
                      );
                    }
                    const a = entry.a;
                    const gain = gainLabel(a.gain, a.percent);
                    return a.user && a.book ? (
                      <li key={a.id} className="flex items-start gap-3 py-3 text-sm">
                        <BookCover title={a.book.title} authors={a.book.authors} src={a.book.cover_url} className="w-8" />
                        <span className="flex min-w-0 flex-1 flex-col gap-2">
                          <span>
                            <Link href={`/people/${a.user.username}`} className="font-medium hover:text-accent">
                              {a.user.display_name}
                            </Link>{" "}
                            {a.percent >= 100 ? "finished" : `is ${Math.floor(a.percent)}% through`}{" "}
                            <Link href={`/books/${a.book.id}`} className="font-medium hover:text-accent">
                              {a.book.title}
                            </Link>
                            {a.percent >= 100 && " 🎉"}
                            {gain && <span className="ml-1.5 text-xs font-medium text-ink-faint tabular-nums">{gain}</span>}
                          </span>
                          <CheerButtons eventId={a.id} cheers={a.cheers} viewerId={viewer?.id ?? null} />
                        </span>
                        <time dateTime={a.created_at} className="shrink-0 text-xs text-ink-faint">
                          {when.format(new Date(a.created_at))}
                        </time>
                      </li>
                    ) : null;
                  })}
                </ul>
              )}
            </CardBody>
          </Card>
        </div>

        <div className="flex flex-col gap-6">
          <Card>
            <CardHeader>
              <CardTitle>League and duels</CardTitle>
              <ButtonLink href="/friends/league" size="sm" variant={duelInvites > 0 || !league.joined ? "primary" : "secondary"}>
                {duelInvites > 0 ? "Answer" : league.joined ? "Open" : "Join"}
              </ButtonLink>
            </CardHeader>
            <CardBody className="flex flex-col gap-1.5 pt-3 text-sm text-ink-muted">
              <p>
                {!league.joined
                  ? "A weekly league with friends, scored in pages read, so every format counts the same."
                  : myLeague && league.rows.length > 1
                    ? `You're ${ordinal(myLeague.rank)} of ${league.rows.length} this week with ${myLeague.points.toLocaleString("en-US")} points.`
                    : `${(myLeague?.points ?? 0).toLocaleString("en-US")} points this week. No friends in the league yet.`}
              </p>
              <p>
                {duelInvites > 0
                  ? `${duelInvites === 1 ? "A friend has" : `${duelInvites} friends have`} challenged you to a duel.`
                  : duelsRunning > 0
                    ? `${duelsRunning} ${duelsRunning === 1 ? "duel" : "duels"} running.`
                    : "Challenge a friend to a duel."}
              </p>
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Find people</CardTitle>
            </CardHeader>
            <CardBody className="flex flex-col gap-3">
              <form className="flex gap-2" role="search">
                <Input name="q" defaultValue={query} placeholder="Name or @username" aria-label="Search people" minLength={2} />
                <Button type="submit" variant="secondary">
                  Search
                </Button>
              </form>
              {query && results.length === 0 && (
                <>
                  <NoResultsSignal kind="people" />
                  <p className="text-sm text-ink-muted">Nobody found.</p>
                </>
              )}
              {results.length > 0 && (
                <ul className="flex flex-col divide-y divide-line">
                  {results.map((p) => (
                    <PersonRow key={p.id} person={p}>
                      {!known.has(p.id) && (
                        <form action={sendFriendRequestAction}>
                          <input type="hidden" name="userId" value={p.id} />
                          <Button type="submit" size="sm" variant="secondary">
                            Add
                          </Button>
                        </form>
                      )}
                    </PersonRow>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Friends</CardTitle>
              <span className="text-sm text-ink-faint">{overview.friends.length}</span>
            </CardHeader>
            <CardBody className="pt-1">
              {overview.friends.length === 0 ? (
                <p className="text-sm text-ink-muted">Search for someone, or add people from your clubs.</p>
              ) : (
                <ul className="flex flex-col divide-y divide-line">
                  {overview.friends.map((p) => (
                    <PersonRow key={p.id} person={p} reading={readingIds.has(p.id)} />
                  ))}
                </ul>
              )}
              {overview.outgoing.length > 0 && (
                <>
                  <h3 className="mt-4 text-sm font-semibold text-ink-muted">Sent</h3>
                  <ul className="flex flex-col divide-y divide-line">
                    {overview.outgoing.map((p) => (
                      <PersonRow key={p.id} person={p}>
                        <FriendshipButton id={p.friendshipId} op="remove" label="Cancel" />
                      </PersonRow>
                    ))}
                  </ul>
                </>
              )}
            </CardBody>
          </Card>

          {overview.blocked.length > 0 && (
            <Card>
              <CardHeader>
                <CardTitle>Blocked</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-2 pt-1">
                <p className="text-xs text-ink-faint">They can&apos;t see you and you can&apos;t see them. They aren&apos;t told.</p>
                <ul className="flex flex-col divide-y divide-line">
                  {overview.blocked.map((p) => (
                    <li key={p.id} className="flex items-center justify-between gap-3 py-2 text-sm">
                      <span>
                        {p.display_name} <span className="text-ink-faint">@{p.username}</span>
                      </span>
                      <form action={blockAction}>
                        <input type="hidden" name="userId" value={p.id} />
                        <input type="hidden" name="op" value="unblock" />
                        <Button type="submit" size="sm" variant="ghost">
                          Unblock
                        </Button>
                      </form>
                    </li>
                  ))}
                </ul>
              </CardBody>
            </Card>
          )}
        </div>
      </div>
    </>
  );
}

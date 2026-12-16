import type { Metadata } from "next";
import Link from "next/link";
import { CheerButtons } from "@/components/cheer-buttons";
import { CheerFeedRow } from "@/components/cheer-feed-row";
import { PersonRow } from "@/components/person-row";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { PresenceAvatar } from "@/components/reading-now";
import { distinctBooks, SocialHero } from "@/components/social-hero";
import { ProgressBar } from "@/components/ui/progress";
import { SectionCard } from "@/components/ui/section-card";
import { groupCheers, readingFor } from "@/domain/social";
import { BookCover } from "@/components/ui/book-cover";
import { Button, ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { SocialTabs } from "@/components/social-tabs";
import { AchievementFeedRow } from "@/components/achievement-feed-item";
import { ordinal } from "@/domain/competition";
import { gainLabel, quoteFeedVerb } from "@/domain/friend-feed";
import { getLeague, getMyDuels } from "@/lib/competition";
import { FriendInboxCards } from "@/components/friend-notes-sections";
import {
  getAchievementFeed,
  getCheerHistory,
  getFriendActivity,
  getFriendsOverview,
  getMyProfile,
  getReadingNow,
  searchPeople,
} from "@/lib/data";
import { getFriendInbox } from "@/lib/friend-notes";
import { markSeen } from "@/lib/notifications";
import { getQuoteFeed } from "@/lib/quotes";
import { getViewer } from "@/lib/supabase/server";
import { blockAction, respondFriendAction, sendFriendRequestAction } from "./actions";
import { NoResultsSignal } from "@/components/usage-stats";

export const metadata: Metadata = { title: "Friends" };

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric" });

/** Timeline rows shown before "Show more", like a book's reading log. */
const FEED_SHOWN = 8;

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
  const [overview, results, viewer, inbox, me, cheers] = await Promise.all([
    getFriendsOverview(),
    searchPeople(query),
    getViewer(),
    getFriendInbox(),
    getMyProfile(),
    getCheerHistory(),
  ]);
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
  // Friends' progress, new achievements and saved quotes, and their cheers on yours, in one
  // timeline, newest first.
  const feed = [
    ...activity.map((a) => ({ kind: "progress" as const, at: a.created_at, a })),
    ...achievements.map((item) => ({ kind: "achievement" as const, at: item.earned_at, item })),
    ...quotes.map((q) => ({ kind: "quotes" as const, at: q.created_at, q })),
    ...groupCheers(cheers).map((g) => ({ kind: "cheers" as const, at: g.latest.created_at, g })),
  ].sort((x, y) => y.at.localeCompare(x.at));
  const readingIds = new Set(readingNow.map((r) => r.user.id));
  const known = new Set([...overview.friends, ...overview.incoming, ...overview.outgoing].map((p) => p.id));

  await seen;
  // The covers up top and the color behind the page: what friends are reading right now,
  // then what they read last.
  const heroBooks = distinctBooks([
    ...readingNow.map((r) => r.book),
    ...activity.map((a) => a.book),
    ...quotes.map((q) => q.book),
  ]);
  const meta = [
    overview.friends.length > 0 && `${overview.friends.length} ${overview.friends.length === 1 ? "friend" : "friends"}`,
    readingNow.length > 0 && `${readingNow.length} reading now`,
  ]
    .filter(Boolean)
    .join(" · ");
  const shown = feed.slice(0, FEED_SHOWN);
  const more = feed.slice(FEED_SHOWN);

  const feedRow = (entry: (typeof feed)[number]) => {
    if (entry.kind === "cheers") {
      return <CheerFeedRow key={`c${entry.g.key}`} group={entry.g} myUsername={me?.username ?? null} time={when.format(new Date(entry.at))} />;
    }
    if (entry.kind === "achievement") {
      return (
        <AchievementFeedRow key={`a${entry.item.id}`} item={entry.item} viewerId={viewer?.id ?? null} time={when.format(new Date(entry.item.earned_at))} />
      );
    }
    if (entry.kind === "quotes") {
      const q = entry.q;
      return (
        <li key={`q${q.id}`} className="flex items-start gap-3 py-3 text-sm">
          <Link href={`/books/${q.book.id}#quotes`} className="shrink-0" tabIndex={-1} aria-hidden>
            <BookCover title={q.book.title} authors={q.book.authors} src={q.book.cover_url} className="w-10" />
          </Link>
          <span className="flex min-w-0 flex-1 flex-col gap-1">
            <span>
              <Link href={`/people/${q.user.username}`} className="font-semibold text-ink hover:text-accent">
                {q.user.display_name}
              </Link>{" "}
              <span className="text-ink-muted">{quoteFeedVerb(q.count)}</span>{" "}
              <Link href={`/books/${q.book.id}#quotes`} className="font-semibold text-ink hover:text-accent">
                {q.book.title}
              </Link>
            </span>
            <time dateTime={q.created_at} className="text-xs text-ink-faint">
              {when.format(new Date(q.created_at))}
            </time>
          </span>
        </li>
      );
    }
    const a = entry.a;
    if (!a.user || !a.book) return null;
    const gain = gainLabel(a.gain, a.percent);
    const done = a.percent >= 100;
    return (
      <li key={a.id} className="flex items-start gap-3 py-3 text-sm">
        <Link href={`/books/${a.book.id}`} className="shrink-0" tabIndex={-1} aria-hidden>
          <BookCover title={a.book.title} authors={a.book.authors} src={a.book.cover_url} className="w-10" />
        </Link>
        <span className="flex min-w-0 flex-1 flex-col gap-1.5">
          <span>
            <Link href={`/people/${a.user.username}`} className="font-semibold text-ink hover:text-accent">
              {a.user.display_name}
            </Link>{" "}
            <span className="text-ink-muted">{done ? "finished" : `is ${Math.floor(a.percent)}% through`}</span>{" "}
            <Link href={`/books/${a.book.id}`} className="font-semibold text-ink hover:text-accent">
              {a.book.title}
            </Link>
            {done && " 🎉"}
          </span>
          {!done && <ProgressBar value={a.percent} label={`${a.user.display_name}: ${Math.floor(a.percent)}%`} className="h-1 max-w-56" />}
          <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
            <span className="text-xs text-ink-faint">
              <time dateTime={a.created_at}>{when.format(new Date(a.created_at))}</time>
              {gain && <span className="tabular-nums"> · {gain}</span>}
            </span>
            <CheerButtons eventId={a.id} cheers={a.cheers} viewerId={viewer?.id ?? null} />
          </span>
        </span>
      </li>
    );
  };

  return (
    <>
      {heroBooks[0] && <CoverBackdrop book={heroBooks[0]} shelf={heroBooks.slice(1)} />}
      <SocialTabs active="friends" />
      <div className="flex flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
        {/* Who you read with, what they're on now and what to answer: the book page's left column. */}
        <div className="flex flex-col gap-4 lg:sticky lg:top-28 lg:w-[23.5rem] lg:shrink-0">
          <SocialHero
            title="Your friends"
            meta={meta}
            description="Friends see your library and progress, even outside a club."
            books={heroBooks}
            people={overview.friends}
          />

          {readingNow.length > 0 && (
            <SectionCard
              title="Reading now"
              aside={
                <span className="flex items-center gap-1.5 text-xs text-ink-faint">
                  <span className="size-2 animate-pulse rounded-full bg-success motion-reduce:animate-none" aria-hidden />
                  Book open
                </span>
              }
            >
              <ul className="flex flex-col divide-y divide-line">
                {readingNow.map((r) => (
                  <li key={r.user.id} className="flex items-center gap-3 py-2.5 first:pt-0 last:pb-0">
                    <Link href={`/people/${r.user.username}`} className="flex min-w-0 flex-1 items-center gap-3 hover:text-accent">
                      <PresenceAvatar name={r.user.display_name} src={r.user.avatar_url} reading />
                      <span className="flex min-w-0 flex-col">
                        <span className="truncate text-sm font-semibold text-ink">{r.user.display_name}</span>
                        <span className="truncate text-xs text-ink-muted">
                          {r.book.title} · {readingFor(r.started_at)}
                        </span>
                      </span>
                    </Link>
                    <Link href={`/books/${r.book.id}`} className="shrink-0" aria-label={r.book.title}>
                      <BookCover title={r.book.title} authors={r.book.authors} src={r.book.cover_url} className="w-8" />
                    </Link>
                  </li>
                ))}
              </ul>
            </SectionCard>
          )}

          {viewer && <FriendInboxCards inbox={inbox} viewerId={viewer.id} filterProfanity={me?.filter_profanity ?? true} />}

          {overview.incoming.length > 0 && (
            <SectionCard title={overview.incoming.length === 1 ? "A friend request" : `${overview.incoming.length} friend requests`}>
              <ul className="flex flex-col divide-y divide-line">
                {overview.incoming.map((p) => (
                  <PersonRow key={p.id} person={p}>
                    <FriendshipButton id={p.friendshipId} op="accept" label="Accept" variant="primary" />
                    <FriendshipButton id={p.friendshipId} op="remove" label="Decline" />
                  </PersonRow>
                ))}
              </ul>
            </SectionCard>
          )}

          <SectionCard
            title="League and duels"
            aside={
              <ButtonLink href="/friends/league" size="sm" variant={duelInvites > 0 || !league.joined ? "primary" : "secondary"}>
                {duelInvites > 0 ? "Answer" : league.joined ? "Open" : "Join"}
              </ButtonLink>
            }
          >
            {league.joined && myLeague ? (
              <p className="flex items-baseline gap-2">
                <span className="font-display text-4xl leading-none font-semibold tracking-tight text-ink">
                  {league.rows.length > 1 ? ordinal(myLeague.rank) : myLeague.points.toLocaleString("en-US")}
                </span>
                <span className="text-sm text-ink-muted">
                  {league.rows.length > 1
                    ? `of ${league.rows.length} this week · ${myLeague.points.toLocaleString("en-US")} points`
                    : "points this week. No friends in the league yet."}
                </span>
              </p>
            ) : (
              <p className="text-sm text-ink-muted">A weekly league with friends, scored in pages read, so every format counts the same.</p>
            )}
            <p className="text-sm text-ink-muted">
              {duelInvites > 0
                ? `${duelInvites === 1 ? "A friend has" : `${duelInvites} friends have`} challenged you to a duel.`
                : duelsRunning > 0
                  ? `${duelsRunning} ${duelsRunning === 1 ? "duel" : "duels"} running.`
                  : "Challenge a friend to a duel."}
            </p>
          </SectionCard>
        </div>

        {/* Columns, not a grid, as on a book's page: cards keep this order on a phone and pack tightly when there's room for two. */}
        <div className="min-w-0 flex-1 gap-5 *:mb-5 *:break-inside-avoid min-[640px]:columns-2 lg:columns-1 xl:columns-2">
          <SectionCard
            id="activity"
            title="Friend activity"
            aside={feed.length > 0 ? <span className="text-xs text-ink-faint">Newest first</span> : null}
          >
            {feed.length === 0 ? (
              <EmptyState title="Quiet for now">When friends log progress, save a quote or cheer you on, it shows up here.</EmptyState>
            ) : (
              <>
                <ul className="-my-3 flex flex-col divide-y divide-line">{shown.map(feedRow)}</ul>
                {more.length > 0 && (
                  <details className="group border-t border-line pt-3">
                    <summary className="flex cursor-pointer list-none items-center justify-center gap-1 text-sm font-medium text-ink-muted hover:text-ink [&::-webkit-details-marker]:hidden">
                      <span className="group-open:hidden">Show {more.length} more</span>
                      <span className="hidden group-open:inline">Show less</span>
                    </summary>
                    <ul className="flex flex-col divide-y divide-line pt-1">{more.map(feedRow)}</ul>
                  </details>
                )}
              </>
            )}
          </SectionCard>

          {/* "All friends": the page's own title is already "Your friends". */}
          <SectionCard
            title="All friends"
            aside={overview.friends.length > 0 ? <span className="text-sm text-ink-faint tabular-nums">{overview.friends.length}</span> : null}
          >
            {overview.friends.length === 0 ? (
              <p className="text-sm text-ink-muted">Search for someone below, or add people from your clubs.</p>
            ) : (
              <ul className="-my-3 flex flex-col divide-y divide-line">
                {overview.friends.map((p) => (
                  <PersonRow key={p.id} person={p} reading={readingIds.has(p.id)} />
                ))}
              </ul>
            )}
            {overview.outgoing.length > 0 && (
              <>
                <h3 className="mt-2 text-xs font-medium tracking-wide text-ink-faint uppercase">Sent</h3>
                <ul className="-mt-2 flex flex-col divide-y divide-line">
                  {overview.outgoing.map((p) => (
                    <PersonRow key={p.id} person={p}>
                      <FriendshipButton id={p.friendshipId} op="remove" label="Cancel" />
                    </PersonRow>
                  ))}
                </ul>
              </>
            )}
          </SectionCard>

          <SectionCard title="Find people">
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
          </SectionCard>

          {overview.blocked.length > 0 && (
            <SectionCard title="Blocked">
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
            </SectionCard>
          )}
        </div>
      </div>
    </>
  );
}

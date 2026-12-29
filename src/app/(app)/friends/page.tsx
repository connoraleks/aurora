import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { CheerButtons } from "@/components/cheer-buttons";
import { CheerFeedRow } from "@/components/cheer-feed-row";
import { CheerFocus } from "@/components/cheer-focus";
import { ReviewFeedRow } from "@/components/review-feed-row";
import { ShelfFeedRow } from "@/components/shelf-feed-row";
import { PersonRow } from "@/components/person-row";
import { YourBooksBackdrop } from "@/components/your-books-backdrop";
import { FriendsBar } from "@/components/friends-bar";
import { distinctBooks } from "@/components/social-hero";
import { ProgressBar } from "@/components/ui/progress";
import { Forward } from "@/components/ui/menu-icons";
import { SectionCard } from "@/components/ui/section-card";
import { groupCheers } from "@/domain/social";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { SocialTabs } from "@/components/social-tabs";
import { AchievementFeedRow } from "@/components/achievement-feed-item";
import { leagueRowText } from "@/domain/competition";
import { gainLabel, quoteFeedVerb, withoutCardFinishes } from "@/domain/friend-feed";
import { orderFriends } from "@/domain/friend-status";
import { getLeague, getMyDuels } from "@/lib/competition";
import { FriendInboxLists } from "@/components/friend-notes-sections";
import { LendIcon, LoanInboxList } from "@/components/lending-sections";
import { lendingRowText, loanInbox } from "@/domain/lending";
import { dayKey } from "@/domain/stats";
import { getFriendsLending, getMyBorrowing, getMyLending } from "@/lib/lending";
import { getViewerTimeZone } from "@/lib/time-zone";
import {
  buildFriendStatuses,
  getAchievementFeed,
  getCheerHistory,
  getFriendActivity,
  getFriendsOverview,
  getMyProfile,
  getLastActive,
  getReadingNow,
  getReviewFeed,
} from "@/lib/data";
import { getFriendInbox } from "@/lib/friend-notes";
import { markSeen } from "@/lib/notifications";
import { preload } from "@/lib/preload";
import { getQuoteFeed } from "@/lib/quotes";
import { getShelfFeed } from "@/lib/shelves";
import { getViewer } from "@/lib/supabase/server";
import { redirect } from "next/navigation";
import { respondFriendAction } from "./actions";
import { BookMenu } from "@/components/book-menu";
import { percentText } from "@/domain/progress";

export const metadata: Metadata = { title: "Friends" };

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric" });

/** Timeline rows shown before "Show more", like a book's reading log. */
const FEED_SHOWN = 8;

function FriendshipButton({ id, op, label, variant = "ghost" }: { id: string; op: "accept" | "remove"; label: string; variant?: "ghost" | "primary" }) {
  return (
    <form action={respondFriendAction}>
      <input type="hidden" name="friendshipId" value={id} />
      <input type="hidden" name="op" value={op} />
      <Button type="submit" size="sm" variant={variant} edge={variant === "ghost" ? "end" : undefined}>
        {label}
      </Button>
    </form>
  );
}

/** A slim row that opens a page under Friends: the lending shelf, the league. `answer`: something there waits on you. */
function SocialRow({ href, title, detail, answer = false, icon }: { href: string; title: string; detail: string; answer?: boolean; icon: ReactNode }) {
  return (
    <Link href={href} className="glass flex items-center gap-3 rounded-2xl px-5 py-3.5 hover:border-line-strong">
      <span aria-hidden className="flex size-9 shrink-0 items-center justify-center rounded-full bg-accent-soft text-accent">
        {icon}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-sm font-semibold text-ink">{title}</span>
        <span className={answer ? "truncate text-xs font-semibold text-accent" : "truncate text-xs text-ink-muted"}>{detail}</span>
      </span>
      <Forward />
    </Link>
  );
}

export default async function FriendsPage({ searchParams }: PageProps<"/friends">) {
  // Search moved to the full friends list; old links keep working.
  const { q } = await searchParams;
  if (typeof q === "string" && q) redirect(`/friends/people?q=${encodeURIComponent(q)}`);
  const seen = markSeen({ friends: true });
  // Two rounds to the database. Everything that doesn't depend on who your friends are
  // starts now, beside the friends list, and is collected with what does.
  const own = Promise.all([getViewer(), getFriendInbox(), getMyProfile(), getCheerHistory(), getLeague(), getMyDuels(), getMyLending(), getMyBorrowing(), getFriendsLending(), getViewerTimeZone()]);
  preload(own);
  const overview = await getFriendsOverview();
  const friendIds = overview.friends.map((f) => f.id);
  const [[viewer, inbox, me, cheers, league, duels, lending, borrowing, friendsLending, timeZone], activity, readingNow, lastActive, achievements, quotes, reviews, shelves] = await Promise.all([
    own,
    getFriendActivity(friendIds),
    getReadingNow(friendIds),
    getLastActive(friendIds),
    getAchievementFeed(overview.friends),
    getQuoteFeed(friendIds),
    getReviewFeed(friendIds),
    getShelfFeed(friendIds),
  ]);
  const myLeague = league.rows.find((r) => r.user_id === viewer?.id);
  const duelInvites = duels.filter((d) => d.status === "pending" && d.opponent_id === viewer?.id).length;
  const duelsRunning = duels.filter((d) => d.status === "active").length;
  // Friends' progress, the books they finished, rated or reviewed, the shelves they shared, new
  // achievements and saved quotes, and their cheers on yours, in one timeline, newest first. A
  // finish shows once, as the card friends can answer.
  const feed = [
    ...withoutCardFinishes(activity, reviews).map((a) => ({ kind: "progress" as const, at: a.created_at, a })),
    ...reviews.map((card) => ({ kind: "review" as const, at: card.at, card })),
    ...shelves.flatMap((shelf) => (shelf.shared_at ? [{ kind: "shelf" as const, at: shelf.shared_at, shelf }] : [])),
    ...achievements.map((item) => ({ kind: "achievement" as const, at: item.earned_at, item })),
    ...quotes.map((q) => ({ kind: "quotes" as const, at: q.created_at, q })),
    ...groupCheers(cheers).map((g) => ({ kind: "cheers" as const, at: g.latest.created_at, g })),
  ].sort((x, y) => y.at.localeCompare(x.at));
  const statuses = buildFriendStatuses(readingNow, activity, lastActive);
  const friends = orderFriends(overview.friends, statuses);
  const today = dayKey(new Date(), timeZone);
  // Requests for your paper books, and borrowed ones that should go back soon.
  const loans = loanInbox(lending, borrowing, today);
  const lendingRow = lendingRowText(friendsLending);
  const forYou = overview.incoming.length + inbox.buddyReads.length + inbox.recommendations.length + inbox.reached.length + inbox.waiting.length + loans.length;
  const leagueRow = leagueRowText({ joined: league.joined, mine: myLeague ?? null, players: league.rows.length, duelInvites, duelsRunning });

  await seen;
  // The color behind the page: what friends are reading right now, then what they read last.
  const heroBooks = distinctBooks([
    ...readingNow.map((r) => r.book),
    ...activity.map((a) => a.book),
    ...quotes.map((q) => q.book),
    ...reviews.map((r) => r.book),
    ...shelves.flatMap((s) => s.books.map((b) => b.book)),
  ]);
  const shown = feed.slice(0, FEED_SHOWN);
  const more = feed.slice(FEED_SHOWN);

  const feedRow = (entry: (typeof feed)[number]) => {
    if (entry.kind === "cheers") {
      return <CheerFeedRow key={`c${entry.g.key}`} group={entry.g} myUsername={me?.username ?? null} time={when.format(new Date(entry.at))} />;
    }
    if (entry.kind === "review") {
      return (
        <ReviewFeedRow
          key={`r${entry.card.id}`}
          card={entry.card}
          viewerId={viewer?.id ?? null}
          filterProfanity={me?.filter_profanity ?? true}
          time={when.format(new Date(entry.at))}
        />
      );
    }
    if (entry.kind === "shelf") {
      return <ShelfFeedRow key={`s${entry.shelf.id}`} shelf={entry.shelf} viewerId={viewer?.id ?? null} filterProfanity={me?.filter_profanity ?? true} time={when.format(new Date(entry.at))} />;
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
          <BookMenu bookId={q.book.id} title={q.book.title} compact className="shrink-0">
            <Link href={`/books/${q.book.id}#quotes`} className="block" tabIndex={-1} aria-hidden>
              <BookCover title={q.book.title} authors={q.book.authors} src={q.book.cover_url} className="w-10" />
            </Link>
          </BookMenu>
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
        <BookMenu bookId={a.book.id} title={a.book.title} compact className="shrink-0">
          <Link href={`/books/${a.book.id}`} className="block" tabIndex={-1} aria-hidden>
            <BookCover title={a.book.title} authors={a.book.authors} src={a.book.cover_url} className="w-10" />
          </Link>
        </BookMenu>
        <span className="flex min-w-0 flex-1 flex-col gap-1.5">
          <span>
            <Link href={`/people/${a.user.username}`} className="font-semibold text-ink hover:text-accent">
              {a.user.display_name}
            </Link>{" "}
            <span className="text-ink-muted">{done ? "finished" : `is ${percentText(a.percent)} through`}</span>{" "}
            <Link href={`/books/${a.book.id}`} className="font-semibold text-ink hover:text-accent">
              {a.book.title}
            </Link>
            {done && " 🎉"}
          </span>
          {!done && <ProgressBar value={a.percent} label={`${a.user.display_name}: ${percentText(a.percent)}`} className="h-1 max-w-56" />}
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
      <YourBooksBackdrop books={heroBooks} />
      <SocialTabs active="friends" />
      <div className="flex flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
        {/* Who you read with and what to answer. The full list, search and suggestions are one tap away (/friends/people). */}
        <div className="flex min-w-0 flex-col gap-4 lg:sticky lg:top-28 lg:w-[23.5rem] lg:shrink-0">
          <FriendsBar friends={friends} statuses={statuses} />

          {/* Everything that waits on you, in one card: requests, paper books to lend or give back, buddy reads, recommendations, notes. */}
          {forYou > 0 && viewer && (
            <SectionCard title="For you" aside={<span className="text-sm text-ink-faint tabular-nums">{forYou}</span>}>
              <div className="-my-3 flex flex-col divide-y divide-line">
                {overview.incoming.length > 0 && (
                  <ul id="requests" className="flex scroll-mt-24 flex-col divide-y divide-line">
                    {overview.incoming.map((p) => (
                      <PersonRow key={p.id} person={p} note="Friend request">
                        <FriendshipButton id={p.friendshipId} op="accept" label="Accept" variant="primary" />
                        <FriendshipButton id={p.friendshipId} op="remove" label="Decline" />
                      </PersonRow>
                    ))}
                  </ul>
                )}
                <LoanInboxList items={loans} today={today} />
                <FriendInboxLists inbox={inbox} viewerId={viewer.id} filterProfanity={me?.filter_profanity ?? true} />
              </div>
            </SectionCard>
          )}

          <SocialRow href="/friends/lending" title={lendingRow.title} detail={lendingRow.detail} icon={<LendIcon />} />
          <SocialRow
            href="/friends/league"
            title={leagueRow.title}
            detail={leagueRow.detail}
            answer={leagueRow.answer}
            icon={
              <svg viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round">
                <path d="M6 3.5h8v4a4 4 0 0 1-8 0v-4ZM6 5H3.5v1A2.5 2.5 0 0 0 6 8.5M14 5h2.5v1A2.5 2.5 0 0 1 14 8.5M10 11.5v3M7 16.5h6" />
              </svg>
            }
          />
        </div>

        <div className="min-w-0 flex-1">
          <SectionCard id="activity" title="Activity" aside={feed.length > 0 ? <span className="text-xs text-ink-faint">Newest first</span> : null}>
            <CheerFocus />
            {feed.length === 0 ? (
              <EmptyState title="Quiet for now">When friends log progress, finish or review a book, share a shelf, save a quote or cheer you on, it shows up here.</EmptyState>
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
        </div>
      </div>
    </>
  );
}

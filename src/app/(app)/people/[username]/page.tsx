import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AccountOptionsMenu } from "@/components/account-menu";
import { ReportButton } from "@/components/report-button";
import { Bookcase } from "@/components/bookcase";
import { ShareLinkButton } from "@/components/share-link-button";
import { TrophyCase } from "@/components/trophy-case";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { GoalRing } from "@/components/reading-goal";
import { Card, CardBody } from "@/components/ui/card";
import { describe, showcase } from "@/domain/achievements";
import { countLabel, filterKind, offersKindFilter, parseKind, parseSort, parseView } from "@/domain/bookcase";
import { getPerson } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { blockAction, respondFriendAction, sendFriendRequestAction } from "../../friends/actions";

export const metadata: Metadata = { title: "Profile" };

export default async function PersonPage({ params, searchParams }: PageProps<"/people/[username]">) {
  const [{ username }, query] = await Promise.all([params, searchParams]);
  const shelfId = typeof query.shelf === "string" ? query.shelf : null;
  const sort = parseSort(query.sort, !!shelfId);
  const view = parseView(query.view);
  const kind = parseKind(query.type);
  const [page, viewer] = await Promise.all([getPerson(username), getViewer()]);
  // A blocked person's profile is invisible (RLS), so this 404s across a block either way.
  if (!page) notFound();
  const { person, isMe, friendship, sharedClubs, shelf, collections, canSeeShelf, acceptsFriendRequests } = page;
  const read = shelf.filter((e) => e.status === "finished").length;
  const achievements = page.achievements.map(describe);

  return (
    <div className="mx-auto flex max-w-5xl flex-col gap-6">
      <header className="flex flex-col gap-4 sm:flex-row sm:items-center">
        <Avatar name={person.display_name} src={person.avatar_url} size="lg" />
        <div className="flex flex-1 flex-col gap-1">
          <h1 className="font-display text-3xl font-semibold tracking-tight">{person.display_name}</h1>
          <p className="text-sm text-ink-faint">@{person.username}</p>
          {person.bio && <p className="text-ink-muted">{person.bio}</p>}
          {person.favorite_genres.length > 0 && (
            <p className="text-sm text-ink-faint">Loves {person.favorite_genres.join(" · ")}</p>
          )}
          {sharedClubs.length > 0 && (
            <div className="flex flex-wrap gap-2 pt-1">
              {sharedClubs.map((c) => (
                <Link key={c.id} href={`/clubs/${c.id}`}>
                  <Badge>{c.name}</Badge>
                </Link>
              ))}
            </div>
          )}
        </div>
        {isMe && (
          <div className="flex flex-wrap items-center gap-2 self-start">
            <ShareLinkButton path={`/people/${person.username}`} title={`${person.display_name}'s books`} label="Share my profile" />
            <AccountOptionsMenu email={viewer?.email ?? null} />
          </div>
        )}
        {!isMe && (
          <div className="flex flex-wrap items-start gap-2">
            {!friendship && acceptsFriendRequests && (
              <form action={sendFriendRequestAction}>
                <input type="hidden" name="userId" value={person.id} />
                <input type="hidden" name="username" value={person.username} />
                <Button type="submit">Add friend</Button>
              </form>
            )}
            {friendship?.status === "pending" && friendship.incoming && (
              <form action={respondFriendAction}>
                <input type="hidden" name="friendshipId" value={friendship.id} />
                <input type="hidden" name="op" value="accept" />
                <input type="hidden" name="username" value={person.username} />
                <Button type="submit">Accept request</Button>
              </form>
            )}
            {friendship?.status === "accepted" && (
              <ButtonLink href={`/friends/league?challenge=${person.id}#challenge`} variant="secondary">
                Challenge to a duel
              </ButtonLink>
            )}
            {friendship && (
              <form action={respondFriendAction}>
                <input type="hidden" name="friendshipId" value={friendship.id} />
                <input type="hidden" name="op" value="remove" />
                <input type="hidden" name="username" value={person.username} />
                <Button type="submit" variant="secondary">
                  {friendship.status === "accepted" ? "Unfriend" : friendship.incoming ? "Decline" : "Cancel request"}
                </Button>
              </form>
            )}
          </div>
        )}
      </header>

      {(page.summary || page.goal) && (
        <section aria-labelledby="reading-title">
          <Card>
            <CardBody className="flex flex-col gap-4">
              <div className="flex items-baseline justify-between gap-3">
                <h2 id="reading-title" className="font-display text-xl font-semibold tracking-tight">
                  Reading
                </h2>
                {isMe && (
                  <Link href="/stats" className="text-sm font-medium text-ink underline-offset-2 hover:underline">
                    See all stats
                  </Link>
                )}
              </div>
              <div className="flex flex-col gap-4 sm:flex-row sm:items-center">
                {page.goal && (
                  <div className="flex items-center gap-3 sm:min-w-64">
                    <GoalRing percent={Math.min(100, Math.round((page.goal.finished / page.goal.books) * 100))} size={56}>
                      <span className="text-sm font-semibold text-ink tabular-nums">{page.goal.finished}</span>
                    </GoalRing>
                    <p className="text-sm text-ink">
                      {page.goal.finished} of {page.goal.books} books toward {isMe ? "your" : "their"} {page.goal.year} goal
                    </p>
                  </div>
                )}
                {page.summary && (
                  <dl className="grid flex-1 grid-cols-2 gap-3 sm:grid-cols-4">
                    <StatFact label={`Read in ${new Date().getFullYear()}`} value={page.summary.books_this_year} />
                    <StatFact label="Day streak" value={page.summary.streak} />
                    <StatFact label="Days this week" value={page.summary.days_this_week} />
                    <StatFact label="All time" value={page.summary.books_all_time} />
                  </dl>
                )}
              </div>
            </CardBody>
          </Card>
        </section>
      )}

      {achievements.length > 0 && (
        <TrophyCase
          views={achievements}
          front={showcase(achievements)}
          isMe={isMe}
          firstName={person.display_name.split(" ")[0]}
        />
      )}

      <section aria-labelledby="bookcase-title" className="flex flex-col gap-4">
        <div className="flex items-baseline justify-between gap-3">
          <h2 id="bookcase-title" className="font-display text-3xl font-semibold tracking-tight">
            {isMe ? "Your bookcase" : `${person.display_name.split(" ")[0]}'s bookcase`}
          </h2>
          {canSeeShelf && shelf.length > 0 && (
            <span className="text-sm text-ink-faint">
              {countLabel(shelf.length)}, {read} read
            </span>
          )}
        </div>
        {isMe && (
          <p className="text-sm text-ink-muted">
            This is what people who can see your library see.{" "}
            <Link href="/settings#privacy" className="font-medium text-ink underline-offset-2 hover:underline">
              Change who can see it
            </Link>
          </p>
        )}
        {!canSeeShelf ? (
          <Card>
            <CardBody>
              <p className="text-sm text-ink-muted">{person.display_name}&apos;s shelf isn&apos;t shared with you.</p>
            </CardBody>
          </Card>
        ) : shelf.length === 0 ? (
          <Card>
            <CardBody>
              <p className="text-sm text-ink-muted">Nothing in the library yet.</p>
            </CardBody>
          </Card>
        ) : (
          <Bookcase
            entries={filterKind(shelf, kind)}
            kind={kind}
            offerKinds={offersKindFilter(shelf, kind)}
            collections={collections}
            base={`/people/${person.username}`}
            view={view}
            sort={sort}
            shelfId={shelfId}
          />
        )}
      </section>

      {!isMe && (
        <div className="flex flex-wrap items-start gap-1 border-t border-line pt-4">
          <form action={blockAction}>
            <input type="hidden" name="userId" value={person.id} />
            <input type="hidden" name="op" value="block" />
            <Button type="submit" size="sm" variant="ghost" className="text-danger">
              Block
            </Button>
          </form>
          <ReportButton subjectType="user" subjectId={person.id} label="Report" />
        </div>
      )}
    </div>
  );
}

function StatFact({ label, value }: { label: string; value: number }) {
  return (
    <div className="flex flex-col">
      <dd className="font-display text-2xl font-semibold text-ink tabular-nums">{value}</dd>
      <dt className="order-first text-xs text-ink-muted">{label}</dt>
    </div>
  );
}

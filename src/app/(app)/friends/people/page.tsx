import type { Metadata } from "next";
import Link from "next/link";
import { FriendStatusRow } from "@/components/friends-bar";
import { PersonRow } from "@/components/person-row";
import { ShareLinkButton } from "@/components/share-link-button";
import { Button } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { SectionCard } from "@/components/ui/section-card";
import { NoResultsSignal } from "@/components/usage-stats";
import { matchFriends, orderFriends, statusOf } from "@/domain/friend-status";
import { suggestionAction, suggestionLabel } from "@/domain/friend-suggestions";
import {
  buildFriendStatuses,
  getFriendActivity,
  getFriendsOverview,
  getFriendSuggestions,
  getMyProfile,
  getLastActive,
  getReadingNow,
  searchPeople,
} from "@/lib/data";
import { blockAction, respondFriendAction, sendFriendRequestAction } from "../actions";
import { BackLink } from "@/components/ui/back-link";

export const metadata: Metadata = { title: "Your friends" };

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

function AddButton({ userId, label = "Add" }: { userId: string; label?: string }) {
  return (
    <form action={sendFriendRequestAction}>
      <input type="hidden" name="userId" value={userId} />
      <Button type="submit" size="sm" variant="secondary">
        {label}
      </Button>
    </form>
  );
}

const count = (n: number) => <span className="text-sm text-ink-faint tabular-nums">{n}</span>;

/**
 * Everyone in one place, a tap from the Friends bar: search (your friends and new people),
 * people you likely know, your friends with what they're reading, requests you sent, and
 * who you blocked. The iPhone app shows the same as a sheet (FriendsListSheet).
 */
export default async function FriendsPeoplePage({ searchParams }: PageProps<"/friends/people">) {
  const { q } = await searchParams;
  const query = typeof q === "string" ? q.trim() : "";
  const [overview, results, suggestions, me] = await Promise.all([
    getFriendsOverview(),
    searchPeople(query),
    query ? [] : getFriendSuggestions(),
    getMyProfile(),
  ]);
  const friendIds = overview.friends.map((f) => f.id);
  const [readingNow, activity, lastActive] = await Promise.all([getReadingNow(friendIds), getFriendActivity(friendIds, 40), getLastActive(friendIds)]);
  const statuses = buildFriendStatuses(readingNow, activity, lastActive);
  const friends = orderFriends(overview.friends, statuses);

  const isFriend = new Set(friendIds);
  const incoming = new Map(overview.incoming.map((p) => [p.id, p.friendshipId]));
  const sent = new Set(overview.outgoing.map((p) => p.id));
  const friendMatches = query ? matchFriends(friends, query) : [];
  const others = results.filter((p) => !isFriend.has(p.id));
  const nobody = query.length >= 2 && friendMatches.length === 0 && others.length === 0;

  return (
    <div className="mx-auto flex w-full max-w-2xl flex-col gap-5">
      <div className="flex flex-col gap-2">
        <BackLink href="/friends" label="Friends" />
        <h1 className="font-display text-3xl font-semibold tracking-tight text-ink">Your friends</h1>
        <p className="text-sm text-ink-muted">Friends see your library and progress, even outside a club.</p>
      </div>

      <form className="flex gap-2" role="search">
        <Input name="q" defaultValue={query} placeholder="Search friends or find people" aria-label="Search friends or find people" minLength={2} />
        <Button type="submit" variant="secondary">
          Search
        </Button>
      </form>

      {query ? (
        <>
          {friendMatches.length > 0 && (
            <SectionCard title="Your friends" aside={count(friendMatches.length)}>
              <ul className="-my-3 flex flex-col divide-y divide-line">
                {friendMatches.map((p) => (
                  <FriendStatusRow key={p.id} person={p} status={statusOf(statuses, p.id)} />
                ))}
              </ul>
            </SectionCard>
          )}
          {others.length > 0 && (
            <SectionCard title={friendMatches.length > 0 ? "More people" : "People"} aside={count(others.length)}>
              <ul className="-my-3 flex flex-col divide-y divide-line">
                {others.map((p) => (
                  <PersonRow key={p.id} person={p}>
                    {incoming.has(p.id) ? (
                      <FriendshipButton id={incoming.get(p.id)!} op="accept" label="Accept" variant="primary" />
                    ) : sent.has(p.id) ? (
                      <span className="self-center text-xs text-ink-faint">Requested</span>
                    ) : (
                      <AddButton userId={p.id} />
                    )}
                  </PersonRow>
                ))}
              </ul>
            </SectionCard>
          )}
          {nobody && (
            <>
              <NoResultsSignal kind="people" />
              <EmptyState
                title="Nobody by that name yet"
                action={me && <ShareLinkButton path={`/people/${me.username}`} title="Add me on Book Worms" label="Invite a friend" />}
              >
                Send them your link. Once they join, they can add you in one tap.
              </EmptyState>
            </>
          )}
          <Link href="/friends/people" className="tap-target self-center text-sm font-medium text-ink-muted hover:text-ink">
            Show everyone
          </Link>
        </>
      ) : (
        <>
          {/* People you likely already know. Nothing at all when there is nobody to suggest. */}
          {suggestions.length > 0 && (
            <SectionCard title="Suggested">
              <ul className="-my-3 flex flex-col divide-y divide-line">
                {suggestions.map((s) => (
                  <PersonRow key={s.id} person={s} note={suggestionLabel(s)}>
                    <AddButton userId={s.id} label={suggestionAction(s.reason)} />
                  </PersonRow>
                ))}
              </ul>
            </SectionCard>
          )}

          <SectionCard title="Your friends" aside={friends.length > 0 ? count(friends.length) : null}>
            {friends.length === 0 ? (
              <p className="text-sm text-ink-muted">No friends yet. Search for someone by name or @username, or add people from your clubs.</p>
            ) : (
              <ul className="-my-3 flex flex-col divide-y divide-line">
                {friends.map((p) => (
                  <FriendStatusRow key={p.id} person={p} status={statusOf(statuses, p.id)} />
                ))}
              </ul>
            )}
          </SectionCard>

          {overview.outgoing.length > 0 && (
            <SectionCard title="Sent" aside={count(overview.outgoing.length)}>
              <ul className="-my-3 flex flex-col divide-y divide-line">
                {overview.outgoing.map((p) => (
                  <PersonRow key={p.id} person={p}>
                    <FriendshipButton id={p.friendshipId} op="remove" label="Cancel" />
                  </PersonRow>
                ))}
              </ul>
            </SectionCard>
          )}

          {overview.blocked.length > 0 && (
            <SectionCard title="Blocked" aside={count(overview.blocked.length)}>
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
                      <Button type="submit" size="sm" variant="ghost" edge="end">
                        Unblock
                      </Button>
                    </form>
                  </li>
                ))}
              </ul>
            </SectionCard>
          )}
        </>
      )}
    </div>
  );
}

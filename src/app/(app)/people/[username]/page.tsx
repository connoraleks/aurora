import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { PasswordForm } from "@/components/password-form";
import { ReportButton } from "@/components/report-button";
import { ShelfItem } from "@/components/shelf-item";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { GoalRing } from "@/components/reading-goal";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { Textarea } from "@/components/ui/field";
import { hasPassword } from "@/domain/auth";
import { getMyProfile, getPerson } from "@/lib/data";
import { createClient } from "@/lib/supabase/server";
import { blockAction, respondFriendAction, sendFriendRequestAction, updateSettingsAction } from "../../friends/actions";

export const metadata: Metadata = { title: "Profile" };

export default async function PersonPage({ params }: PageProps<"/people/[username]">) {
  const { username } = await params;
  const [page, me] = await Promise.all([getPerson(username), getMyProfile()]);
  // A blocked person's profile is invisible (RLS), so this 404s across a block either way.
  if (!page) notFound();
  const { person, isMe, friendship, sharedClubs, reading } = page;
  const canSeeShelf = isMe || friendship?.status === "accepted" || sharedClubs.length > 0;
  // Fresh from the auth server: the token's copy of the metadata lags a password change.
  const account = isMe ? (await (await createClient()).auth.getUser()).data.user : null;

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <header className="flex flex-col gap-4 sm:flex-row sm:items-center">
        <Avatar name={person.display_name} src={person.avatar_url} size="lg" />
        <div className="flex flex-1 flex-col gap-1">
          <h1 className="font-display text-3xl font-semibold tracking-tight">{person.display_name}</h1>
          <p className="text-sm text-ink-faint">@{person.username}</p>
          {person.bio && <p className="text-ink-muted">{person.bio}</p>}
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
        {!isMe && (
          <div className="flex flex-wrap items-start gap-2">
            {!friendship && (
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

      {page.goal && (
        <Card className="mb-6">
          <CardBody className="flex items-center gap-4">
            <GoalRing percent={Math.min(100, Math.round((page.goal.finished / page.goal.books) * 100))} size={56}>
              <span className="text-sm font-semibold text-ink tabular-nums">{page.goal.finished}</span>
            </GoalRing>
            <p className="text-ink">
              {page.goal.finished} of {page.goal.books} books toward {isMe ? "your" : "their"} {page.goal.year} goal
            </p>
          </CardBody>
        </Card>
      )}

      <Card>
        <CardHeader>
          <CardTitle>Reading</CardTitle>
        </CardHeader>
        <CardBody className="pt-1">
          {!canSeeShelf ? (
            <p className="text-sm text-ink-muted">Become friends to see what {person.display_name} is reading.</p>
          ) : reading.length === 0 ? (
            <p className="text-sm text-ink-muted">Nothing on the shelf yet.</p>
          ) : (
            <ul className="flex flex-col divide-y divide-line">
              {reading.map((entry) => (
                <li key={entry.id}>
                  <ShelfItem entry={entry} />
                </li>
              ))}
            </ul>
          )}
        </CardBody>
      </Card>

      {isMe && me && (
        <Card>
          <CardHeader>
            <CardTitle>Settings</CardTitle>
          </CardHeader>
          <CardBody>
            <form action={updateSettingsAction} className="flex flex-col gap-4">
              <label className="flex flex-col gap-1.5 text-sm font-medium">
                Bio
                <Textarea name="bio" defaultValue={me.bio ?? ""} maxLength={500} placeholder="What do you like to read?" />
              </label>
              <label className="flex items-start gap-2 text-sm">
                <input type="checkbox" name="filterProfanity" defaultChecked={me.filter_profanity} className="mt-1 accent-accent" />
                <span>
                  <span className="font-medium">Filter strong language</span>
                  <span className="block text-ink-muted">Masks swear words in other people&apos;s comments.</span>
                </span>
              </label>
              <div>
                <Button type="submit" size="sm">
                  Save
                </Button>
              </div>
            </form>
          </CardBody>
        </Card>
      )}

      {account && (
        <Card>
          <CardHeader>
            <CardTitle>Sign-in</CardTitle>
          </CardHeader>
          <CardBody>
            <PasswordForm email={account.email ?? null} hasPassword={hasPassword(account.user_metadata)} />
          </CardBody>
        </Card>
      )}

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

import type { Metadata } from "next";
import { Alert } from "@/components/ui/alert";
import { ClubCardView } from "@/components/club-card";
import { Button, ButtonLink, buttonClasses } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { PageHeader } from "@/components/ui/page-header";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PendingButton } from "@/components/ui/pending-button";
import { SocialTabs } from "@/components/social-tabs";
import { inviteSummary, type MyClubInvite } from "@/domain/club-invites";
import { getMyClubInvites } from "@/lib/club-invites";
import { getClubCards, getMyClubs } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { joinWithCodeAction, respondToClubInviteAction } from "./actions";

export const metadata: Metadata = { title: "Clubs" };

/** Type or paste an invite code: the website's match for "Join with a code" in the iPhone app. */
function JoinWithCode({ failed }: { failed: boolean }) {
  return (
    <details className="group" open={failed}>
      <summary className={buttonClasses({ variant: "secondary", className: "cursor-pointer list-none [&::-webkit-details-marker]:hidden" })}>
        Join with a code
      </summary>
      <form action={joinWithCodeAction} className="mt-3 flex max-w-md flex-col gap-2">
        <label htmlFor="invite-code" className="text-sm text-ink-muted">
          Paste the invite link, or type the code.
        </label>
        <div className="flex gap-2">
          <Input id="invite-code" name="code" required placeholder="XXXXX-XXXXX" autoComplete="off" autoCapitalize="characters" className="font-mono" />
          <Button type="submit">Continue</Button>
        </div>
        {failed && <Alert tone="danger">That doesn&apos;t look like an invite code. Codes are 10 letters and numbers.</Alert>}
      </form>
    </details>
  );
}

/** Invites friends sent you from inside the app: see the club, then accept or decline. */
function InvitesForYou({ invites }: { invites: MyClubInvite[] }) {
  if (invites.length === 0) return null;
  return (
    <Card className="mb-6" id="invites">
      <CardHeader>
        <CardTitle>{invites.length === 1 ? "You're invited" : `${invites.length} invites`}</CardTitle>
      </CardHeader>
      <CardBody className="pt-1">
        <ul className="flex flex-col divide-y divide-line">
          {invites.map((invite) => (
            <li key={invite.id} className="flex flex-wrap items-center gap-3 py-3">
              {invite.current_book_title ? (
                <BookCover title={invite.current_book_title} authors={[]} src={invite.current_book_cover} className="w-9" />
              ) : (
                <Avatar name={invite.club_name} size="md" />
              )}
              <span className="flex min-w-[12rem] flex-1 flex-col">
                <span className="font-medium">{invite.club_name}</span>
                <span className="text-sm text-ink-muted">{inviteSummary(invite)}</span>
                {invite.club_description && <span className="mt-1 line-clamp-2 text-sm text-ink-faint">{invite.club_description}</span>}
              </span>
              <form action={respondToClubInviteAction} className="flex shrink-0 gap-2">
                <input type="hidden" name="inviteId" value={invite.id} />
                <PendingButton type="submit" name="answer" value="accept" className={buttonClasses({ size: "sm" })}>
                  Join
                </PendingButton>
                <PendingButton type="submit" name="answer" value="decline" className={buttonClasses({ size: "sm", variant: "ghost" })}>
                  Decline
                </PendingButton>
              </form>
            </li>
          ))}
        </ul>
      </CardBody>
    </Card>
  );
}

export default async function ClubsPage({ searchParams }: PageProps<"/clubs">) {
  const [clubs, cards, params, timeZone, invites] = await Promise.all([
    getMyClubs(),
    getClubCards(),
    searchParams,
    getViewerTimeZone(),
    getMyClubInvites(),
  ]);
  const badCode = params.code === "invalid";
  return (
    <>
      <SocialTabs active="clubs" />
      <PageHeader eyebrow="Clubs" title="Your clubs" />
      {params.invite === "gone" && (
        <Alert tone="danger" className="mb-4">
          That invite isn&apos;t open any more.
        </Alert>
      )}
      <InvitesForYou invites={invites} />
      {clubs.length === 0 ? (
        <EmptyState title="You're not in any clubs yet">Start one for your friends, or join with an invite someone sent you.</EmptyState>
      ) : (
        <ul className="grid grid-cols-1 gap-4 min-[600px]:grid-cols-2">
          {clubs.map((club) => (
            <li key={club.id}>
              <ClubCardView club={club} card={cards.get(club.id)} timeZone={timeZone} />
            </li>
          ))}
        </ul>
      )}
      <div className="mt-6 flex flex-wrap items-start gap-3">
        <ButtonLink href="/clubs/new">Start a club</ButtonLink>
        <JoinWithCode failed={badCode} />
      </div>
    </>
  );
}

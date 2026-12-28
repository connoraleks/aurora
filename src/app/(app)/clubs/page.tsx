import type { Metadata } from "next";
import { Alert } from "@/components/ui/alert";
import { ClubCardView } from "@/components/club-card";
import { Button, ButtonLink, buttonClasses } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Card } from "@/components/ui/card";
import { SectionCard } from "@/components/ui/section-card";
import { YourBooksBackdrop } from "@/components/your-books-backdrop";
import { distinctBooks, SocialHero } from "@/components/social-hero";
import { formatMeetingTime } from "@/domain/meetings";
import { PendingButton } from "@/components/ui/pending-button";
import { SaveForm } from "@/components/ui/save-form";
import { SocialTabs } from "@/components/social-tabs";
import { inviteSummary, type MyClubInvite } from "@/domain/club-invites";
import { getMyClubInvites } from "@/lib/club-invites";
import { loadClubLooks } from "@/lib/club-look";
import { getClubCards, getMyClubs } from "@/lib/data";
import { createClient } from "@/lib/supabase/server";
import { cn } from "@/lib/cn";
import { getViewerTimeZone } from "@/lib/time-zone";
import { joinWithCodeAction, respondToClubInviteAction, undoDeclineAction } from "./actions";

export const metadata: Metadata = { title: "Clubs" };

/** Type or paste an invite code: the website's match for "Join with a code" in the iPhone app. */
function JoinWithCode({ failed, fieldId }: { failed: boolean; fieldId: string }) {
  return (
    <details className="group" open={failed}>
      <summary className={buttonClasses({ variant: "secondary", className: "cursor-pointer list-none [&::-webkit-details-marker]:hidden" })}>
        Join with a code
      </summary>
      <form action={joinWithCodeAction} className="mt-3 flex max-w-md flex-col gap-2">
        <label htmlFor={fieldId} className="text-sm text-ink-muted">
          Paste the invite link, or type the code.
        </label>
        <div className="flex gap-2">
          <Input id={fieldId} name="code" required placeholder="XXXXX-XXXXX" autoComplete="off" autoCapitalize="characters" className="font-mono" />
          <Button type="submit">Continue</Button>
        </div>
        {failed && <Alert tone="danger">That doesn&apos;t look like an invite code. Codes are 10 letters and numbers.</Alert>}
      </form>
    </details>
  );
}

/**
 * Start a club, or join one with a code. A reader who is already in a club sees their clubs
 * first on a phone, so the page shows this below the list there and in the side column on a
 * laptop: `fieldId` keeps the two code fields apart.
 */
function StartOrJoin({ failed, fieldId, className }: { failed: boolean; fieldId: string; className?: string }) {
  return (
    <Card className={cn("flex flex-col gap-3 p-5", className)}>
      <div className="flex flex-wrap items-start gap-3">
        <ButtonLink href="/clubs/new">Start a club</ButtonLink>
        <JoinWithCode failed={failed} fieldId={fieldId} />
      </div>
      <p className="text-xs text-ink-faint">Got an invite link? Opening it takes you straight to the club.</p>
    </Card>
  );
}

/** Invites friends sent you from inside the app: see the club, then accept or decline. */
function InvitesForYou({ invites }: { invites: MyClubInvite[] }) {
  if (invites.length === 0) return null;
  return (
    <SectionCard id="invites" title={invites.length === 1 ? "You're invited" : `${invites.length} invites`}>
      <ul className="-my-3 flex flex-col divide-y divide-line">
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
              <SaveForm action={respondToClubInviteAction} undo={undoDeclineAction} className="flex shrink-0 gap-2">
                <input type="hidden" name="inviteId" value={invite.id} />
                <input type="hidden" name="clubName" value={invite.club_name} />
                <PendingButton type="submit" name="answer" value="accept" className={buttonClasses({ size: "sm" })}>
                  Join
                </PendingButton>
                <PendingButton type="submit" name="answer" value="decline" className={buttonClasses({ size: "sm", variant: "ghost" })}>
                  Decline
                </PendingButton>
              </SaveForm>
            </li>
          ))}
      </ul>
    </SectionCard>
  );
}

export default async function ClubsPage({ searchParams }: PageProps<"/clubs">) {
  const [clubs, cards, params, timeZone, invites, looks] = await Promise.all([
    getMyClubs(),
    getClubCards(),
    searchParams,
    getViewerTimeZone(),
    getMyClubInvites(),
    createClient().then(loadClubLooks),
  ]);
  const badCode = params.code === "invalid";
  // What your clubs are reading, for the covers up top and the color behind the page.
  const heroBooks = distinctBooks(
    clubs.map((club) => {
      const card = cards.get(club.id);
      return card?.bookId && card.bookTitle ? { id: card.bookId, title: card.bookTitle, authors: card.bookAuthors, cover_url: card.coverUrl } : null;
    }),
  );
  const next = clubs
    .map((club) => cards.get(club.id)?.meeting)
    .filter((m) => m != null)
    .sort((a, b) => a.startsAt.localeCompare(b.startsAt))[0];
  const meta = [
    clubs.length > 0 && `${clubs.length} ${clubs.length === 1 ? "club" : "clubs"}`,
    next && `next meeting ${formatMeetingTime(next.startsAt, timeZone ?? next.timeZone, { withZone: true })}`,
  ]
    .filter(Boolean)
    .join(" · ");

  return (
    <>
      <YourBooksBackdrop books={heroBooks} />
      <SocialTabs active="clubs" />
      <div className="flex flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
        <div className="flex flex-col gap-4 lg:sticky lg:top-28 lg:w-[23.5rem] lg:shrink-0">
          <SocialHero
            title="Your clubs"
            meta={meta}
            description={clubs.length === 0 ? "Start one for your friends, or join with an invite someone sent you." : "Read together, meet up, and talk it over without spoilers."}
            books={heroBooks}
          />
          <InvitesForYou invites={invites} />
          <StartOrJoin failed={badCode} fieldId="invite-code" className={clubs.length > 0 ? "max-lg:hidden" : undefined} />
        </div>

        <div className="flex min-w-0 flex-1 flex-col gap-5">
          {clubs.length === 0 ? (
            // The header above already says how to start or join one, so this says what lands here.
            <EmptyState title="You're not in any clubs yet">Clubs you start or join show up here, with each one&apos;s book and next meeting.</EmptyState>
          ) : (
            <ul className={clubs.length === 1 ? "grid grid-cols-1 gap-5" : "grid grid-cols-1 gap-5 min-[640px]:grid-cols-2 lg:grid-cols-1 xl:grid-cols-2"}>
              {clubs.map((club) => (
                <li key={club.id}>
                  <ClubCardView club={club} card={cards.get(club.id)} look={looks.get(club.id)} timeZone={timeZone} />
                </li>
              ))}
            </ul>
          )}
          {clubs.length > 0 && <StartOrJoin failed={badCode} fieldId="invite-code-below" className="lg:hidden" />}
        </div>
      </div>
    </>
  );
}

import type { Metadata } from "next";
import { Alert } from "@/components/ui/alert";
import { ClubCardView } from "@/components/club-card";
import { Button, ButtonLink, buttonClasses } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { PageHeader } from "@/components/ui/page-header";
import { getClubCards, getMyClubs } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { joinWithCodeAction } from "./actions";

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

export default async function ClubsPage({ searchParams }: PageProps<"/clubs">) {
  const [clubs, cards, params, timeZone] = await Promise.all([getMyClubs(), getClubCards(), searchParams, getViewerTimeZone()]);
  const badCode = params.code === "invalid";
  return (
    <>
      <PageHeader title="Clubs" />
      {clubs.length === 0 ? (
        <EmptyState title="You're not in any clubs yet">Start one for your friends, or join with an invite code someone sent you.</EmptyState>
      ) : (
        <ul className="grid gap-4 min-[600px]:grid-cols-2">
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

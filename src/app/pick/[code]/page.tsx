import type { Metadata } from "next";
import { headers } from "next/headers";
import { Wordmark } from "@/components/brand";
import { MakeYourOwn } from "@/components/make-your-own";
import { ButtonLink } from "@/components/ui/button";
import { UsageStatsMount } from "@/components/usage-stats-mount";
import { inviteDevice } from "@/domain/invites";
import { PICK_VOTE_MIN, PICK_VOTE_PATH, pickVoteHeading, pickVotePath, pickVoteResult, pickVoteTimeLeft, votesLabel, type PickVote } from "@/domain/pick-vote";
import { SUPPORT_EMAIL } from "@/domain/site";
import { SITE_OPEN_GRAPH } from "@/lib/link-preview";
import { getPickVote } from "@/lib/pick-vote";
import { getViewer } from "@/lib/supabase/server";
import { PickVoteBallot } from "./ballot";

/** "Help me pick": what a friend sees when they open the link, signed in or not. */

const titles = (vote: PickVote) => vote.books.map((b) => b.title);
const listed = (names: string[]) => (names.length < 2 ? names.join("") : `${names.slice(0, -1).join(", ")} or ${names.at(-1)}`);

export async function generateMetadata({ params }: PageProps<"/pick/[code]">): Promise<Metadata> {
  const vote = await getPickVote((await params).code);
  // Meant for the people it's sent to, not for search results.
  const robots = { index: false, follow: false };
  if (!vote) return { title: "Help me pick", robots };
  const title = pickVoteHeading(vote.name);
  const description = vote.closed ? pickVoteResult(vote) : `${listed(titles(vote))}? Vote for one. You don't need an account.`;
  const images = [{ url: `${pickVotePath(vote.code)}/picture`, width: 1080, height: 1080, alt: title }];
  return {
    title: { absolute: `${title} · Book Worms` },
    description,
    robots,
    openGraph: { ...SITE_OPEN_GRAPH, title, description, url: pickVotePath(vote.code), images },
    twitter: { card: "summary_large_image", title, description, images },
  };
}

export default async function PickVotePage({ params }: PageProps<"/pick/[code]">) {
  const [viewer, vote, headerList] = await Promise.all([getViewer(), params.then((p) => getPickVote(p.code)), headers()]);
  const device = inviteDevice(headerList.get("user-agent"));
  const gone = !vote || vote.books.length < PICK_VOTE_MIN;
  return (
    <div className="mx-auto flex min-h-dvh max-w-4xl flex-col gap-8 px-5 py-6">
      {viewer && <UsageStatsMount />}
      <header className="flex items-center justify-between gap-4">
        <Wordmark href={viewer ? "/home" : "/"} />
        {!viewer && (
          <ButtonLink href="/sign-in" variant="secondary" size="sm">
            Sign in
          </ButtonLink>
        )}
      </header>
      <main id="main" tabIndex={-1} className="flex flex-1 flex-col gap-10">
        {gone ? (
          <section className="glass flex flex-col items-start gap-4 rounded-[28px] p-card">
            <div className="flex flex-col gap-1.5">
              <h1 className="font-display text-2xl font-semibold tracking-tight">This vote isn&apos;t here</h1>
              <p className="text-ink-muted">Check the link for a typo. If it&apos;s right, whoever asked has taken the vote down.</p>
            </div>
          </section>
        ) : (
          <section aria-labelledby="pick-vote" className="flex flex-col gap-7">
            <div className="flex flex-col gap-2">
              <h1 id="pick-vote" className="font-display text-4xl font-semibold tracking-tight text-balance sm:text-5xl">
                {pickVoteHeading(vote.name)}
              </h1>
              <p className="text-ink-muted" aria-live="polite">
                <Standing vote={vote} />
              </p>
            </div>
            <PickVoteBallot vote={vote} />
            {vote.mine && (
              <div>
                <ButtonLink href={PICK_VOTE_PATH} variant="secondary">
                  Manage your vote
                </ButtonLink>
              </div>
            )}
          </section>
        )}
        {!viewer && <MakeYourOwn device={device} />}
      </main>
      {!gone && !vote.mine && (
        <footer className="pb-6 text-sm text-ink-muted">
          <a href={`mailto:${SUPPORT_EMAIL}?subject=${encodeURIComponent(`Report: ${pickVotePath(vote.code)}`)}`} className="tap-target underline underline-offset-4">
            Report this page
          </a>
        </footer>
      )}
    </div>
  );
}

/** The line under the question: how it went, how it stands, or what to do. */
function Standing({ vote }: { vote: PickVote }) {
  if (vote.closed) return `${pickVoteResult(vote)}. ${vote.total > 0 ? `${votesLabel(vote.total)} in all.` : ""}`.trim();
  const left = pickVoteTimeLeft(vote.closesAt);
  if (vote.mine) return `This is your vote, as friends see it. ${left}.`;
  if (vote.votedFor) return `Thanks, your vote is in. You can switch until it closes. ${left}.`;
  return `Vote for one. You'll see the count after. ${left}.`;
}

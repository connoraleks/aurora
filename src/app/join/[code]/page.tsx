import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { UsageStatsMount } from "@/components/usage-stats-mount";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { normalizeInviteCode } from "@/domain/invites";
import { APP_STORE_URL, appStoreBanner } from "@/domain/site";
import { SITE_OPEN_GRAPH } from "@/lib/link-preview";
import { getMyProfile } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";

type InvitePreview = { club_id: string; club_name: string; member_count: number; role: string };

async function previewInvite(code: string): Promise<InvitePreview | undefined> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("preview_club_invite", { p_code: code });
  return (data as InvitePreview[] | null)?.[0];
}

// Invite links get shared in group chats, so the preview names the club. Only someone holding
// the code sees it, the same as opening the link.
export async function generateMetadata({ params }: PageProps<"/join/[code]">): Promise<Metadata> {
  const code = normalizeInviteCode((await params).code);
  const invite = await previewInvite(code);
  if (!invite) return { title: "Join a club" };
  // With the app installed, Safari's banner opens this invite in it.
  const itunes = appStoreBanner(`/join/${code}`);
  const members = Number(invite.member_count);
  const title = `Join ${invite.club_name} on Book Worms`;
  const description = `You're invited to read along with ${invite.club_name} (${members} ${members === 1 ? "member" : "members"}). Track your progress in any format and chat without spoilers.`;
  return {
    title: { absolute: title },
    description,
    openGraph: { ...SITE_OPEN_GRAPH, title, description, url: `/join/${code}` },
    twitter: { card: "summary_large_image", title, description },
    itunes,
  };
}

async function join(formData: FormData) {
  "use server";
  const code = normalizeInviteCode(String(formData.get("code") ?? ""));
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("redeem_club_invite", { p_code: code });
  if (error || !data) redirect(`/join/${code}?failed=1`);
  await trackUsage("Club.joined", { "Club.via": "invite link" });
  // New members pick a name first, then land in the club they just joined.
  const me = await getMyProfile();
  if (me && !me.onboarded_at) redirect(`/welcome?next=${encodeURIComponent(`/clubs/${data}`)}`);
  redirect(`/clubs/${data}`);
}

export default async function JoinPage({ params, searchParams }: PageProps<"/join/[code]">) {
  const code = normalizeInviteCode((await params).code);
  const failed = (await searchParams).failed === "1";
  const viewer = await getViewer();
  const invite = await previewInvite(code);

  return (
    <main id="main" tabIndex={-1} className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      {viewer && <UsageStatsMount />}
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <Card>
          <CardBody className="flex flex-col gap-5">
            {!invite || failed ? (
              <>
                <h1 className="font-display text-2xl font-semibold">This invite doesn&rsquo;t work</h1>
                <p className="text-ink-muted">
                  It may have expired, been revoked or used up. Ask whoever sent it for a new one.
                </p>
              </>
            ) : (
              <>
                <p className="text-sm text-ink-muted">You&rsquo;re invited to join</p>
                <h1 className="font-display text-3xl font-semibold tracking-tight">{invite.club_name}</h1>
                <p className="text-sm text-ink-muted">
                  {invite.member_count} {Number(invite.member_count) === 1 ? "member" : "members"}
                  {invite.role === "admin" ? " · you'll join as an admin" : ""}
                </p>
                {viewer ? (
                  <form action={join}>
                    <input type="hidden" name="code" value={code} />
                    <Button type="submit" size="lg" className="w-full">
                      Join club
                    </Button>
                  </form>
                ) : (
                  <ButtonLink href={`/sign-in?next=${encodeURIComponent(`/join/${code}`)}`} size="lg">
                    Sign in to join
                  </ButtonLink>
                )}
              </>
            )}
          </CardBody>
        </Card>
        {invite && !failed && (
          <p className="text-center text-sm text-ink-muted">
            On an iPhone?{" "}
            <a href={APP_STORE_URL} className="font-semibold text-accent underline-offset-4 hover:underline">
              Get Book Worms on the App Store
            </a>
            , then tap this invite link again to open it in the app.
          </p>
        )}
      </div>
    </main>
  );
}

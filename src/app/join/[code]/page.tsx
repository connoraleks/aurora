import type { Metadata } from "next";
import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { AppStoreInviteLink } from "@/components/app-store-invite-link";
import { InstallAppButton } from "@/components/install-app";
import { UsageStatsMount } from "@/components/usage-stats-mount";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { Button, ButtonLink } from "@/components/ui/button";
import { parseClubLook } from "@/domain/club-look";
import { SHOWING_JOIN, showingPath, showingPreview } from "@/domain/club-showing";
import { Card, CardBody } from "@/components/ui/card";
import {
  inviteDevice,
  JOIN_INTENT_COOKIE,
  JOIN_INTENT_MAX_AGE_SECONDS,
  normalizeInviteCode,
  type InviteDevice,
} from "@/domain/invites";
import { APP_STORE_URL, appStoreBanner } from "@/domain/site";
import { SITE_OPEN_GRAPH } from "@/lib/link-preview";
import { getMyProfile } from "@/lib/data";
import { inviteShowing, isClubMember, previewInvite } from "@/lib/club-invite-preview";
import { createClient, getViewer } from "@/lib/supabase/server";
import { trackUsage } from "@/lib/usage-stats";
import { AutoJoin } from "./auto-join";
import { ShowingPage } from "./showing";

// Invite links get shared in group chats, so the preview names the club. Only someone holding
// the code sees it, the same as opening the link.
export async function generateMetadata({ params }: PageProps<"/join/[code]">): Promise<Metadata> {
  const code = normalizeInviteCode((await params).code);
  const invite = await previewInvite(code);
  if (!invite) return { title: "Join a club" };
  // With the app installed, Safari's banner opens this invite in it.
  const itunes = appStoreBanner(`/join/${code}`);
  const showing = inviteShowing(invite);
  if (showing) {
    const { title, description } = showingPreview(invite.club_name, showing);
    const images = showing.books.length ? [{ url: `/join/${code}/picture`, width: 1080, height: 1080, alt: title }] : undefined;
    return {
      title: { absolute: `${title} · Book Worms` },
      description,
      // Meant for the people it's sent to, not for search results.
      robots: { index: false, follow: false },
      openGraph: { ...SITE_OPEN_GRAPH, title, description, url: `/join/${code}`, ...(images && { images }) },
      twitter: { card: "summary_large_image", title, description, ...(images && { images }) },
      itunes,
    };
  }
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
  (await cookies()).delete(JOIN_INTENT_COOKIE);
  const supabase = await createClient();
  // Asked before joining: a link with one place left has none after.
  const showing = inviteShowing(await previewInvite(code));
  const { data, error } = await supabase.rpc("redeem_club_invite", { p_code: code });
  if (error || !data) redirect(`/join/${code}?failed=1`);
  await trackUsage("Club.joined", { "Club.via": "invite link" });
  // New members pick a name first, then land in the club they just joined, or on the vote they came for.
  const landing = showingPath(String(data), showing);
  const me = await getMyProfile();
  if (me && !me.onboarded_at) redirect(`/welcome?next=${encodeURIComponent(landing)}`);
  redirect(landing);
}

/**
 * Signed out: remember that this person asked to join, then sign in or make an account. Back on
 * this page afterwards they're joined straight away (AutoJoin) instead of tapping Join twice.
 */
async function signInToJoin(formData: FormData) {
  "use server";
  const code = normalizeInviteCode(String(formData.get("code") ?? ""));
  (await cookies()).set(JOIN_INTENT_COOKIE, code, {
    httpOnly: true,
    secure: process.env.NODE_ENV === "production",
    sameSite: "lax",
    path: "/",
    maxAge: JOIN_INTENT_MAX_AGE_SECONDS,
  });
  redirect(`/sign-in?next=${encodeURIComponent(`/join/${code}`)}`);
}

export default async function JoinPage({ params, searchParams }: PageProps<"/join/[code]">) {
  const code = normalizeInviteCode((await params).code);
  const failed = (await searchParams).failed === "1";
  const [viewer, invite, cookieStore, headerList] = await Promise.all([getViewer(), previewInvite(code), cookies(), headers()]);
  const device = inviteDevice(headerList.get("user-agent"));
  const member = viewer && invite ? await isClubMember(invite.club_id, viewer.id) : false;
  const usable = Boolean(invite) && !failed;
  const look = parseClubLook(invite);
  const members = Number(invite?.member_count ?? 0);
  // Asked to join while signed out and now signed in: join without a second tap.
  const autoJoin = Boolean(usable && viewer && !member && cookieStore.get(JOIN_INTENT_COOKIE)?.value === code);
  const showing = usable ? inviteShowing(invite) : null;

  if (invite && showing) {
    return (
      <>
        {viewer && <UsageStatsMount />}
        <ShowingPage
          code={code}
          clubId={invite.club_id}
          clubName={invite.club_name}
          look={look}
          members={members}
          showing={showing}
          signedIn={Boolean(viewer)}
          isMember={member}
          joinForm={<JoinForm code={code} clubName={invite.club_name} label={SHOWING_JOIN[showing.stage]} signedIn={Boolean(viewer)} autoJoin={autoJoin} />}
          appLine={<AppLine device={device} code={code} />}
        />
      </>
    );
  }

  return (
    <main id="main" tabIndex={-1} className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      {viewer && <UsageStatsMount />}
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark href={viewer ? "/home" : "/"} />
        <Card>
          <CardBody className="flex flex-col gap-5">
            {!usable || !invite ? (
              <>
                <h1 className="font-display text-2xl font-semibold">This invite doesn&rsquo;t work</h1>
                <p className="text-ink-muted">
                  It may have expired, been revoked or used up. Ask whoever sent it for a new link.
                </p>
                <ButtonLink href={viewer ? "/clubs" : "/"} variant="secondary" size="lg">
                  {viewer ? "Go to your clubs" : "See what Book Worms is"}
                </ButtonLink>
              </>
            ) : member ? (
              <>
                <ClubEmblem look={look} clubName={invite.club_name} size={72} />
                <p className="text-sm text-ink-muted">You&rsquo;re already in</p>
                <h1 className="font-display text-3xl font-semibold tracking-tight">{invite.club_name}</h1>
                <ButtonLink href={`/clubs/${invite.club_id}`} size="lg">
                  Open club
                </ButtonLink>
              </>
            ) : (
              <>
                <ClubEmblem look={look} clubName={invite.club_name} size={72} />
                <p className="text-sm text-ink-muted">You&rsquo;re invited to join</p>
                <h1 className="font-display text-3xl font-semibold tracking-tight">{invite.club_name}</h1>
                <ClubMotto look={look} />
                <p className="text-sm text-ink-muted">
                  {members} {members === 1 ? "member" : "members"}
                  {invite.role === "admin" ? " · you'll join as an admin" : ""}
                </p>
                <JoinForm code={code} clubName={invite.club_name} label="Join club" signedIn={Boolean(viewer)} autoJoin={autoJoin} />
              </>
            )}
          </CardBody>
        </Card>
        {usable && !member && <AppLine device={device} code={code} />}
      </div>
    </main>
  );
}

/** The button that joins: straight away signed in, by way of signing in or making an account signed out. */
function JoinForm({ code, clubName, label, signedIn, autoJoin }: { code: string; clubName: string; label: string; signedIn: boolean; autoJoin: boolean }) {
  return (
    <form action={signedIn ? join : signInToJoin} className="flex flex-col gap-3">
      <input type="hidden" name="code" value={code} />
      {autoJoin ? (
        <AutoJoin clubName={clubName} label={label} />
      ) : (
        <Button type="submit" size="lg" className="w-full">
          {label}
        </Button>
      )}
      {!signedIn && (
        <p className="text-center text-sm text-ink-muted">
          New to Book Worms? You&rsquo;ll make an account with your email first. It takes a minute.
        </p>
      )}
    </form>
  );
}

/** Where to read next to the website: the iPhone app, a home screen icon, or both. */
function AppLine({ device, code }: { device: InviteDevice; code: string }) {
  if (device === "iphone") {
    return (
      <p className="text-center text-sm text-ink-muted">
        Rather use the app?{" "}
        <AppStoreInviteLink code={code} className="font-semibold text-accent underline-offset-4 hover:underline">
          Get Book Worms on the App Store
        </AppStoreInviteLink>
        . We copy this invite as you go, so once it&rsquo;s installed you can tap <span className="text-ink">Paste invite</span>{" "}
        in the app.
      </p>
    );
  }
  if (device === "android") {
    return (
      <div className="flex flex-col items-center gap-3 text-center text-sm text-ink-muted">
        <p>
          No Android app needed. Book Worms works right here, and you can keep it on your home screen like an app.
        </p>
        <InstallAppButton fallback="In Chrome, open the ⋮ menu and tap Add to Home screen." />
      </div>
    );
  }
  return (
    <p className="text-center text-sm text-ink-muted">
      Also on iPhone and iPad:{" "}
      <a href={APP_STORE_URL} className="font-semibold text-accent underline-offset-4 hover:underline">
        get Book Worms on the App Store
      </a>
      .
    </p>
  );
}

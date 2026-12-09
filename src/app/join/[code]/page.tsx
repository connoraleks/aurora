import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { normalizeInviteCode } from "@/domain/invites";
import { getMyProfile } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Join a club" };

async function join(formData: FormData) {
  "use server";
  const code = normalizeInviteCode(String(formData.get("code") ?? ""));
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("redeem_club_invite", { p_code: code });
  if (error || !data) redirect(`/join/${code}?failed=1`);
  // New members pick a name first, then land in the club they just joined.
  const me = await getMyProfile();
  if (me && !me.onboarded_at) redirect(`/welcome?next=${encodeURIComponent(`/clubs/${data}`)}`);
  redirect(`/clubs/${data}`);
}

export default async function JoinPage({ params, searchParams }: PageProps<"/join/[code]">) {
  const code = normalizeInviteCode((await params).code);
  const failed = (await searchParams).failed === "1";
  const supabase = await createClient();
  const viewer = await getViewer();
  const { data } = await supabase.rpc("preview_club_invite", { p_code: code });
  const invite = (data as { club_id: string; club_name: string; member_count: number; role: string }[] | null)?.[0];

  return (
    <div className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <Card>
          <CardBody className="flex flex-col gap-5">
            {!invite || failed ? (
              <>
                <h1 className="font-display text-2xl font-semibold">This invite doesn&rsquo;t work</h1>
                <p className="text-ink-muted">It may have expired, been revoked or used up. Ask whoever sent it for a new one.</p>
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
      </div>
    </div>
  );
}

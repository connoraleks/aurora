import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { UsageStatsMount } from "@/components/usage-stats-mount";
import { clubIdFromPath } from "@/domain/invites";
import { getMyProfile } from "@/lib/data";
import { createClient } from "@/lib/supabase/server";
import { safeNextPath } from "@/lib/safe-next";
import { WelcomeForm } from "./welcome-form";

export const metadata: Metadata = { title: "Welcome" };

export default async function WelcomePage({ searchParams }: PageProps<"/welcome">) {
  const params = await searchParams;
  const next = safeNextPath(typeof params.next === "string" ? params.next : null);
  const profile = await getMyProfile();
  if (!profile) redirect("/sign-in");
  if (profile.onboarded_at) redirect(next);
  // Just joined a club from an invite (the join sends new accounts here first): say so.
  const clubId = clubIdFromPath(next);
  const club = clubId
    ? (await (await createClient()).from("clubs").select("name").eq("id", clubId).maybeSingle()).data
    : null;

  return (
    <main id="main" tabIndex={-1} className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <UsageStatsMount />
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-3xl font-semibold tracking-tight">Set up your profile</h1>
          <p className="text-ink-muted">
            {club
              ? `You're in ${club.name}. Pick how your clubmates will see you, then we'll take you there.`
              : "This is how your friends and clubs will see you."}
          </p>
        </div>
        <WelcomeForm userId={profile.id} username={profile.username} displayName={profile.display_name} pictureUrl={profile.avatar_url} next={next} />
      </div>
    </main>
  );
}

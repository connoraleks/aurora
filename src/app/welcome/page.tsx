import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { UsageStatsMount } from "@/components/usage-stats-mount";
import { getMyProfile } from "@/lib/data";
import { safeNextPath } from "@/lib/safe-next";
import { WelcomeForm } from "./welcome-form";

export const metadata: Metadata = { title: "Welcome" };

export default async function WelcomePage({ searchParams }: PageProps<"/welcome">) {
  const params = await searchParams;
  const next = safeNextPath(typeof params.next === "string" ? params.next : null);
  const profile = await getMyProfile();
  if (!profile) redirect("/sign-in");
  if (profile.onboarded_at) redirect(next);

  return (
    <main id="main" tabIndex={-1} className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <UsageStatsMount />
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-3xl font-semibold tracking-tight">Make it yours</h1>
          <p className="text-ink-muted">This is how your friends and clubs will see you.</p>
        </div>
        <WelcomeForm username={profile.username} displayName={profile.display_name} next={next} />
      </div>
    </main>
  );
}

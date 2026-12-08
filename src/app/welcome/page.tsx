import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { getMyProfile } from "@/lib/data";
import { WelcomeForm } from "./welcome-form";

export const metadata: Metadata = { title: "Welcome" };

export default async function WelcomePage() {
  const profile = await getMyProfile();
  if (!profile) redirect("/sign-in");
  if (profile.onboarded_at) redirect("/home");

  return (
    <div className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-3xl font-semibold tracking-tight">Make it yours</h1>
          <p className="text-ink-muted">This is how your friends and clubs will see you.</p>
        </div>
        <WelcomeForm username={profile.username} displayName={profile.display_name} />
      </div>
    </div>
  );
}

import Link from "next/link";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { ThemeCycleButton } from "@/components/theme-toggle";
import { TimeZoneSync } from "@/components/time-zone-sync";
import { Avatar } from "@/components/ui/avatar";
import { getMyProfile } from "@/lib/data";
import { NavLinks } from "./nav-links";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  const profile = await getMyProfile();
  if (!profile) redirect("/sign-in");
  if (!profile.onboarded_at) redirect("/welcome");

  return (
    <div className="flex min-h-dvh flex-col">
      <TimeZoneSync />
      <header className="sticky top-0 z-10 bg-bg/60 backdrop-blur-xl sm:bg-transparent sm:backdrop-blur-none">
        <div className="mx-auto grid h-20 max-w-6xl grid-cols-[1fr_auto_1fr] items-center gap-4 px-5">
          <Wordmark href="/home" />
          <nav aria-label="Main" className="hidden sm:block">
            <NavLinks />
          </nav>
          {/* col-start-3: on phones the nav is hidden, so without it this lands in the middle column. */}
          <div className="col-start-3 flex items-center justify-end gap-1">
            <ThemeCycleButton />
            <Link
              href={`/people/${profile.username}`}
              className="flex items-center gap-2 rounded-full p-0.5 hover:ring-2 hover:ring-line-strong"
              title="Your profile and settings"
            >
              <Avatar name={profile.display_name} src={profile.avatar_url} size="sm" />
              <span className="sr-only">Your profile</span>
            </Link>
            <form action="/auth/sign-out" method="post">
              <button
                type="submit"
                className="rounded-full px-3 py-1.5 text-sm text-ink-muted hover:bg-surface-sunken hover:text-ink"
              >
                Sign out
              </button>
            </form>
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-6xl flex-1 px-5 pt-6 pb-32 sm:pt-10 sm:pb-16">{children}</main>

      <nav aria-label="Main" className="fixed inset-x-4 bottom-[max(1rem,env(safe-area-inset-bottom))] z-10 sm:hidden">
        <NavLinks mobile />
      </nav>
    </div>
  );
}

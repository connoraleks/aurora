import Link from "next/link";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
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
      <header className="sticky top-0 z-10 border-b border-line bg-bg/85 backdrop-blur">
        <div className="mx-auto flex h-16 max-w-5xl items-center justify-between gap-4 px-5">
          <Wordmark href="/home" />
          <nav aria-label="Main" className="hidden sm:block">
            <NavLinks />
          </nav>
          <div className="flex items-center gap-3">
            <Link href={`/people/${profile.username}`} className="flex items-center gap-3 rounded-md hover:text-ink">
              <span className="hidden text-sm text-ink-muted md:inline">@{profile.username}</span>
              <Avatar name={profile.display_name} src={profile.avatar_url} size="sm" />
            </Link>
            <form action="/auth/sign-out" method="post">
              <button type="submit" className="rounded-md px-2 py-1 text-sm text-ink-muted hover:bg-surface-sunken hover:text-ink">
                Sign out
              </button>
            </form>
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-5xl flex-1 px-5 pt-8 pb-28 sm:pb-12">{children}</main>

      <nav aria-label="Main" className="fixed inset-x-0 bottom-0 border-t border-line bg-surface/95 pb-[env(safe-area-inset-bottom)] backdrop-blur sm:hidden">
        <NavLinks mobile />
      </nav>
    </div>
  );
}

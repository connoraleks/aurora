import type { CSSProperties } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { AccountThemeButton } from "@/components/account-theme";
import { AccountThemeSync } from "@/components/theme-toggle";
import { TimeZoneSync } from "@/components/time-zone-sync";
import { Avatar } from "@/components/ui/avatar";
import { backdropScale } from "@/domain/settings";
import { getMyProfile, getMySettings } from "@/lib/data";
import { NavLinks } from "./nav-links";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  // In parallel: these were two back-to-back trips to the database on every page.
  const [profile, settings] = await Promise.all([getMyProfile(), getMySettings()]);
  if (!profile) redirect("/sign-in");
  if (!profile.onboarded_at) redirect("/welcome");

  return (
    <div
      className="flex min-h-dvh flex-col"
      data-backdrop={settings.backdrop_style}
      style={{ "--backdrop-scale": backdropScale(settings) } as CSSProperties}
    >
      <TimeZoneSync />
      <AccountThemeSync theme={settings.saved ? settings.theme : null} />
      <header className="sticky top-0 z-10 bg-bg/60 backdrop-blur-xl sm:bg-transparent sm:backdrop-blur-none">
        <div className="mx-auto grid h-20 max-w-6xl grid-cols-[1fr_auto_1fr] items-center gap-4 px-5">
          <Wordmark href="/home" />
          <nav aria-label="Main" className="hidden sm:block">
            <NavLinks />
          </nav>
          {/* col-start-3: on phones the nav is hidden, so without it this lands in the middle column. */}
          <div className="col-start-3 flex items-center justify-end gap-1">
            <AccountThemeButton />
            <Link
              href="/settings"
              className="grid size-9 place-items-center rounded-full text-ink-muted hover:bg-surface-sunken hover:text-ink"
              title="Settings"
            >
              <svg viewBox="0 0 24 24" className="size-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
                <circle cx="12" cy="12" r="3" />
                <path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" />
              </svg>
              <span className="sr-only">Settings</span>
            </Link>
            <Link
              href={`/people/${profile.username}`}
              className="flex items-center gap-2 rounded-full p-0.5 hover:ring-2 hover:ring-line-strong"
              title="Your profile"
            >
              <Avatar name={profile.display_name} src={profile.avatar_url} size="sm" />
              <span className="sr-only">Your profile</span>
            </Link>
            {/* On phones, Sign out lives in Settings to keep the header to three icons. */}
            <form action="/auth/sign-out" method="post" className="hidden sm:block">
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

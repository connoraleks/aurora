import type { CSSProperties } from "react";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { AccountMenu } from "@/components/account-menu";
import { AchievementUnlocks } from "@/components/achievement-unlocks";
import { AccountThemeButton } from "@/components/account-theme";
import { AccountThemeSync } from "@/components/theme-toggle";
import { TimeZoneSync } from "@/components/time-zone-sync";
import { WhatsNewPopup } from "@/components/whats-new";
import { releasesFor } from "@/domain/whats-new";
import { backdropScale } from "@/domain/settings";
import { getMyProfile, getMySettings } from "@/lib/data";
import { NotificationBadgesProvider, NotificationBell } from "@/components/notification-badges";
import { getNotificationBadges, getNotifySettings } from "@/lib/notifications";
import { StickyHeader } from "@/components/sticky-header";
import { UsageStats } from "@/components/usage-stats";
import { getViewer } from "@/lib/supabase/server";
import { hashUser, usageStatsAppId } from "@/lib/usage-stats";
import { NavLinks } from "./nav-links";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  // In parallel: these were two back-to-back trips to the database on every page.
  const [profile, settings, badges, notify, viewer] = await Promise.all([
    getMyProfile(),
    getMySettings(),
    getNotificationBadges(),
    getNotifySettings(),
    getViewer(),
  ]);
  if (!profile) redirect("/sign-in");
  if (!profile.onboarded_at) redirect("/welcome");

  return (
    <NotificationBadgesProvider initial={badges}>
    <div
      className="flex min-h-dvh flex-col"
      data-backdrop={settings.backdrop_style}
      style={{ "--backdrop-scale": backdropScale(settings) } as CSSProperties}
    >
      <TimeZoneSync saved={notify.time_zone} />
      {viewer && usageStatsAppId() && (
        <UsageStats appId={usageStatsAppId()} clientUser={hashUser(viewer.id)} testMode={process.env.VERCEL_ENV !== "production"} />
      )}
      <AchievementUnlocks />
      <WhatsNewPopup releases={releasesFor("web")} joinedAt={profile.onboarded_at} />
      <AccountThemeSync theme={settings.saved ? settings.theme : null} />
      <StickyHeader>
        <div className="mx-auto grid h-20 max-w-6xl grid-cols-[1fr_auto_1fr] items-center gap-4 px-5">
          <Wordmark href="/home" />
          <nav aria-label="Main" className="hidden sm:block">
            <NavLinks me={profile.username} />
          </nav>
          {/* col-start-3: on phones the nav is hidden, so without it this lands in the middle column. */}
          <div className="col-start-3 flex items-center justify-end gap-1">
            <NotificationBell />
            <AccountThemeButton />
            <AccountMenu
              displayName={profile.display_name}
              username={profile.username}
              avatarUrl={profile.avatar_url}
            />
          </div>
        </div>
      </StickyHeader>

      <main id="main" tabIndex={-1} className="mx-auto w-full max-w-6xl flex-1 px-5 pt-6 pb-32 sm:pt-10 sm:pb-16">{children}</main>

      <nav aria-label="Main" className="fixed inset-x-4 bottom-[max(1rem,env(safe-area-inset-bottom))] z-10 sm:hidden">
        <NavLinks mobile me={profile.username} />
      </nav>
    </div>
    </NotificationBadgesProvider>
  );
}

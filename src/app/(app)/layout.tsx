import { Suspense, type CSSProperties } from "react";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { BackTrail } from "@/components/back-trail";
import { AchievementUnlocks } from "@/components/achievement-unlocks";
import { AccountThemeSync } from "@/components/theme-toggle";
import { MakeItYoursSeen } from "@/components/make-it-yours-seen";
import { TimeZoneSync } from "@/components/time-zone-sync";
import { WhatsNewPopup } from "@/components/whats-new";
import { releasesFor } from "@/domain/whats-new";
import { WHATS_NEW } from "@/domain/whats-new-list";
import { backdropScale } from "@/domain/settings";
import { getMyProfile, getMySettings } from "@/lib/data";
import { NotificationBadgesProvider, NotificationBell } from "@/components/notification-badges";
import { getNotificationBadges, getNotifySettings } from "@/lib/notifications";
import { SettingsLink } from "@/components/settings-link";
import { HeaderSearch, MobileSearchButton } from "@/components/search-link";
import { StickyHeader } from "@/components/sticky-header";
import { UsageStatsMount } from "@/components/usage-stats-mount";
import { UpdateReady } from "@/components/update-ready";
import { InstallAppHint } from "@/components/install-app";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { ThemeWash, themeClasses, themeStyle } from "@/components/profile-space";
import { washStops } from "@/domain/app-theme";
import { getMakeItYoursState } from "@/lib/make-it-yours";
import { getMyAppCovers, getMyAppTheme } from "@/lib/profile-space";
import { cn } from "@/lib/cn";
import { ReadingTimerBar } from "@/components/reading-timer-bar";
import { getMyReadingTimer } from "@/lib/reading-timer";
import { UnsavedTextGuard } from "@/components/unsaved-text-guard";
import { NoteLayer } from "@/components/ui/note";
import { NavLinks } from "./nav-links";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  // In parallel: these were two back-to-back trips to the database on every page.
  const [profile, settings, badges, notify, appTheme, covers, timer, makeItYours] = await Promise.all([
    getMyProfile(),
    getMySettings(),
    getNotificationBadges(),
    getNotifySettings(),
    getMyAppTheme(),
    getMyAppCovers(),
    // The reading timer's bar, on every page while one runs (one small row, read in parallel).
    getMyReadingTimer(),
    getMakeItYoursState(),
  ]);
  if (!profile) redirect("/sign-in");
  if (!profile.onboarded_at) redirect("/welcome");

  // New each time the server draws this layout, which is after every save (see AchievementUnlocks).
  const drawnAt = new Date().toISOString();
  const washes = !!appTheme && !!washStops(appTheme);

  return (
    <NotificationBadgesProvider initial={badges}>
    <div
      // Your theme across the app (Customize your page > "Use these colors across the app"): accent,
      // heading font and backdrop for everything below. A friend's page sets theirs on top.
      className={cn("flex min-h-dvh flex-col", appTheme && themeClasses(appTheme, "app"))}
      // Pop-ups drawn over the whole page go here, not on <body>, so they keep these colors (ui/theme-root.ts).
      data-theme-root
      data-backdrop={settings.backdrop_style}
      data-icon-size={settings.icon_size}
      style={{
        "--backdrop-scale": backdropScale(settings),
        ...(appTheme ? themeStyle(appTheme) : {}),
        // Your backdrop color is washing the app: a page's cover glow lays it under its cover.
        ...(washes ? { "--app-wash": 1 } : {}),
      } as CSSProperties}
    >
      <TimeZoneSync saved={notify.time_zone} />
      <Suspense fallback={null}>
        <BackTrail me={profile.username} />
      </Suspense>
      <UsageStatsMount />
      <UnsavedTextGuard />
      <AchievementUnlocks drawnAt={drawnAt} />
      {makeItYours === "seen" && <MakeItYoursSeen me={profile.id} />}
      {/* One thing at a time: Make it yours opens first, and What's new waits for a later visit. */}
      {makeItYours !== "due" && <WhatsNewPopup releases={releasesFor("web", WHATS_NEW)} joinedAt={profile.onboarded_at} />}
      <UpdateReady />
      <AccountThemeSync theme={settings.saved ? settings.theme : null} />
      {/* Before <main>, so it covers the app's plain glow but a page's own cover glow paints over
          it (and lays the same wash under its cover); a profile's backdrop sits above both. */}
      {washes && !covers[0] && <ThemeWash layer="app" />}
      {/* Every screen glows with your theme book, over your theme's color when it has one. */}
      {covers[0] && <CoverBackdrop book={covers[0]} shelf={covers.slice(1)} layer="app" />}
      <StickyHeader>
        <div className="mx-auto grid h-20 max-w-6xl grid-cols-[1fr_auto_1fr] items-center gap-4 px-5">
          <Wordmark href="/home" />
          <nav aria-label="Main" className="hidden sm:block">
            <NavLinks me={profile.username} photo={profile.avatar_url} />
          </nav>
          {/* col-start-3: on phones the nav is hidden, so without it this lands in the middle column. */}
          {/* Pulled out by the blank ring around the last icon, so the gear itself ends where the page's cards end. */}
          <div className="col-start-3 -mr-[calc((var(--icon-target)-var(--icon-glyph))/2)] flex items-center justify-end gap-1">
            {/* Your profile is the You tab; the gear is the one way into Settings (your theme is on your profile, under Customize). */}
            {/* Search on every page: a box on wide screens, a magnifier in between (phones have the round button by the tab bar). */}
            <HeaderSearch />
            <NotificationBell />
            <SettingsLink />
          </div>
        </div>
      </StickyHeader>

      <main id="main" tabIndex={-1} className="mx-auto w-full max-w-6xl flex-1 px-5 pt-6 pb-32 sm:pt-10 sm:pb-16">
        {/* Android phones only: there is no Android app, so offer the home screen icon. */}
        <InstallAppHint />
        {timer && <ReadingTimerBar timer={timer} />}
        {children}
      </main>

      <div data-tab-bar className="fixed inset-x-4 bottom-[max(1rem,env(safe-area-inset-bottom))] z-10 flex items-center gap-2 sm:hidden">
        <nav aria-label="Main" className="min-w-0 flex-1">
          <NavLinks mobile me={profile.username} photo={profile.avatar_url} />
        </nav>
        <MobileSearchButton />
      </div>
      <NoteLayer />
    </div>
    </NotificationBadgesProvider>
  );
}

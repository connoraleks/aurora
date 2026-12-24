import type { Metadata } from "next";
import Link from "next/link";
import { PasswordForm } from "@/components/password-form";
import { GoalForm } from "@/components/reading-goal";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { hasPassword } from "@/domain/auth";
import { notifyPrefs } from "@/domain/notifications";
import { APP_STORE_URL, DATA_CREDITS, SUPPORT_EMAIL } from "@/domain/site";
import { upcomingGoalYear } from "@/domain/stats";
import { countOperatorOpenReports, getMyProfile, getMySettings, isOperator } from "@/lib/data";
import { getLeagueJoined } from "@/lib/competition";
import { loadFinishMoment } from "@/lib/finish-moment";
import { getNotifySettings } from "@/lib/notifications";
import { loadPublicPageChoice } from "@/lib/public-page";
import { loadYearGoal } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getMyAppTheme } from "@/lib/profile-space";
import { usageStatsAppId } from "@/lib/usage-stats";
import { themeName } from "@/domain/app-theme";
import { DeleteAccount } from "./delete-account";
import { FeedbackForm, UsageStatsSetting } from "./feedback";
import { AppearanceSettings, LeagueSetting, PrivacySettings, ReadingSettings } from "./preferences";
import { NotificationSettings } from "./notification-settings";
import { ProfileForm } from "./profile-form";
import { SectionNav } from "./section-nav";

export const metadata: Metadata = { title: "Settings" };

const SECTIONS = [
  ["profile", "Profile"],
  ["appearance", "Appearance"],
  ["reading", "Reading"],
  ["notifications", "Notifications"],
  ["privacy", "Privacy"],
  ["import", "Import"],
  ["account", "Account"],
  ["feedback", "Feedback"],
  ["about", "About"],
] as const;

export default async function SettingsPage() {
  const [profile, settings, viewer, notify, operator, openReports, leagueJoined, appTheme] = await Promise.all([
    getMyProfile(),
    getMySettings(),
    getViewer(),
    getNotifySettings(),
    isOperator(),
    countOperatorOpenReports(),
    getLeagueJoined(),
    getMyAppTheme(),
  ]);
  if (!profile || !viewer) return null;

  const year = new Date().getFullYear();
  const supabase = await createClient();
  // In December next year's goal can be set ahead.
  const nextYear = upcomingGoalYear(new Date().toISOString().slice(0, 10));
  const [{ data: goal }, nextGoal, { data: auth }, finishMoment, publicPage] = await Promise.all([
    loadYearGoal(supabase, viewer.id, year, "UTC", () => 0).then((data) => ({ data })),
    nextYear ? loadYearGoal(supabase, viewer.id, nextYear, "UTC", () => 0) : null,
    // Fresh from the auth server: the token's copy of the metadata lags a password change.
    supabase.auth.getUser(),
    loadFinishMoment(supabase, viewer.id),
    loadPublicPageChoice(supabase, viewer.id),
  ]);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <PageHeader eyebrow="Your account" title={<>Make it <em>yours</em></>} />

      <SectionNav sections={SECTIONS} />

      <Card id="profile" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Profile</CardTitle>
          <Link href={`/people/${profile.username}`} className="tap-target text-sm text-ink-muted hover:text-ink">
            View profile
          </Link>
        </CardHeader>
        <CardBody>
          <ProfileForm profile={profile} userId={viewer.id} />
        </CardBody>
      </Card>

      <Card id="appearance" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Appearance</CardTitle>
        </CardHeader>
        <CardBody>
          <AppearanceSettings initial={settings} theme={themeName(settings.theme, appTheme)} finishMoment={finishMoment} />
        </CardBody>
      </Card>

      <Card id="reading" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Reading</CardTitle>
        </CardHeader>
        <CardBody className="flex flex-col gap-6">
          <ReadingSettings initial={settings} filterProfanity={profile.filter_profanity} />
          <div className="flex flex-col gap-2 border-t border-line pt-5">
            <h3 className="text-sm font-medium text-ink">{year} reading goal</h3>
            <GoalForm year={year} current={goal ? { unit: goal.unit, target: goal.target } : null} />
          </div>
          {nextYear && (
            <div className="flex flex-col gap-2 border-t border-line pt-5">
              <h3 className="text-sm font-medium text-ink">{nextYear} reading goal</h3>
              <p className="text-sm text-ink-muted">Starts January 1.</p>
              <GoalForm
                key={nextYear}
                year={nextYear}
                current={nextGoal ? { unit: nextGoal.unit, target: nextGoal.target } : null}
              />
            </div>
          )}
          <div className="flex flex-col gap-1 border-t border-line pt-5">
            <h3 className="text-sm font-medium text-ink">Log Audible from a screenshot</h3>
            <p className="text-sm text-ink-muted">
              On iPhone, share a screenshot of Audible&rsquo;s player to Book Worms to save your place.{" "}
              <Link href="/audible" className="underline underline-offset-4">
                How it works
              </Link>
            </p>
          </div>
        </CardBody>
      </Card>

      <Card id="notifications" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Notifications</CardTitle>
          <Link href="/notifications" className="tap-target text-sm text-ink-muted hover:text-ink">
            See all
          </Link>
        </CardHeader>
        <CardBody>
          <NotificationSettings initial={notifyPrefs(notify.notify)} email={viewer.email} />
        </CardBody>
      </Card>

      <Card id="privacy" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Privacy</CardTitle>
          <Link href="/friends/people" className="tap-target text-sm text-ink-muted hover:text-ink">
            Blocked people
          </Link>
        </CardHeader>
        <CardBody>
          <PrivacySettings initial={settings} publicPage={publicPage} />
          <div className="mt-6 border-t border-line pt-6">
            <LeagueSetting initial={leagueJoined} />
          </div>
        </CardBody>
      </Card>

      <Card id="import" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Import</CardTitle>
        </CardHeader>
        <CardBody className="flex flex-col gap-3">
          <p className="text-sm text-ink-muted">
            Bring your reading history from Goodreads, StoryGraph, Hardcover or Audible, or take your library to Goodreads.
          </p>
          <div className="flex flex-wrap gap-2">
            <ButtonLink href="/shelf/import" variant="secondary">
              Import your books
            </ButtonLink>
            <a
              href="/api/v1/me/export/goodreads"
              download
              className="glass rounded-full px-4 py-2 text-sm font-medium text-ink hover:bg-surface-sunken"
            >
              Library for Goodreads (CSV)
            </a>
          </div>
        </CardBody>
      </Card>

      <Card id="account" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Account</CardTitle>
        </CardHeader>
        <CardBody className="flex flex-col gap-6">
          <div className="flex flex-col gap-1">
            <p className="text-sm font-medium text-ink">Signed in as</p>
            <p className="text-ink-muted">{viewer.email ?? "No email on file"}</p>
          </div>

          <div id="password" className="flex scroll-mt-40 flex-col gap-2 border-t border-line pt-5">
            <p className="text-sm font-medium text-ink">Password</p>
            <PasswordForm email={auth.user?.email ?? viewer.email} hasPassword={hasPassword(auth.user?.user_metadata)} />
          </div>

          <div className="flex flex-wrap gap-2 border-t border-line pt-5">
            {operator && (
              <Link href="/reports" className="glass rounded-full px-4 py-2 text-sm font-medium text-ink hover:bg-surface-sunken">
                Reports inbox{openReports > 0 ? ` (${openReports})` : ""}
              </Link>
            )}
            <a
              href="/api/v1/me/export"
              download
              className="glass rounded-full px-4 py-2 text-sm font-medium text-ink hover:bg-surface-sunken"
            >
              Download my data
            </a>
          </div>

          {/* Its own row, as in the iPhone app: it used to be one of four look-alike pills. */}
          <form action="/auth/sign-out" method="post" className="flex flex-col gap-2 border-t border-line pt-5">
            <p className="text-sm text-ink-muted">Signing out leaves your books and settings saved to your account.</p>
            <div>
              <Button type="submit" variant="secondary">
                Sign out
              </Button>
            </div>
          </form>

          <DeleteAccount username={profile.username} />
        </CardBody>
      </Card>

      <Card id="feedback" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>Help improve Book Worms</CardTitle>
        </CardHeader>
        <CardBody className="flex flex-col gap-6">
          <FeedbackForm />
          {/* No switch until stats are really collected: an "on" switch that sends nothing
              misleads people, and the App Store privacy label declares no usage data yet. */}
          {usageStatsAppId() && (
            <div className="border-t border-line pt-5">
              <UsageStatsSetting initialOn={settings.share_usage_stats} />
            </div>
          )}
        </CardBody>
      </Card>

      <Card id="about" className="scroll-mt-40">
        <CardHeader>
          <CardTitle>About</CardTitle>
        </CardHeader>
        <CardBody className="flex flex-col gap-4 text-sm text-ink-muted">
          <p>
            Need help, or want to tell us something? Email{" "}
            <a href={`mailto:${SUPPORT_EMAIL}`} className="text-ink underline underline-offset-4">
              {SUPPORT_EMAIL}
            </a>
            .
          </p>
          <div className="flex flex-wrap gap-2">
            {(
              [
                ["/whats-new", "What's new"],
                ["/support", "Support"],
                ["/support#paid-for", "How it's paid for"],
                ["/terms", "Terms of Use"],
                ["/privacy", "Privacy"],
                ["/acknowledgements", "Acknowledgements"],
                [APP_STORE_URL, "Get the iPhone app"],
              ] as const
            ).map(([href, label]) => (
              <Link key={href} href={href} className="glass rounded-full px-4 py-2 font-medium text-ink hover:bg-surface-sunken">
                {label}
              </Link>
            ))}
          </div>
          <p>
            Book data from{" "}
            {DATA_CREDITS.map((c, i) => (
              <span key={c.name}>
                {i > 0 && (i === DATA_CREDITS.length - 1 ? " and " : ", ")}
                <a href={c.url} target="_blank" rel="noreferrer" className="underline underline-offset-4">
                  {c.name}
                </a>
              </span>
            ))}
            . Covers and descriptions belong to their publishers and authors.
          </p>
        </CardBody>
      </Card>
    </div>
  );
}

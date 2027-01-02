import type { Metadata } from "next";
import Link from "next/link";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { Fragment, Suspense, type ReactNode } from "react";
import { NextReadCard } from "@/components/next-read";
import { ContinueReading } from "@/components/continue-reading";
import { ContinueReadingClub, ContinueReadingClubLoading } from "@/components/continue-reading-club";
import { NewForYou } from "@/components/new-for-you";
import { ClearableCheers } from "@/components/clear-cheers";
import { getMyNotifications } from "@/lib/notifications";
import { getMakeItYoursState } from "@/lib/make-it-yours";
import { CurrentReadsBackdrop } from "@/components/your-books-backdrop";
import { ReadingGoal } from "@/components/reading-goal";
import { ShelfItem } from "@/components/shelf-item";
import { WeekBars, streakText } from "@/components/stats";
import { RingStack } from "@/components/daily-rings";
import { MorphCover } from "@/components/cover-morph";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { ClubCardView } from "@/components/club-card";
import { clubReading, HOME_CLUB_CARDS } from "@/domain/club-cards";
import {
  GETTING_STARTED_COOKIE,
  homeLead,
  homeRows,
  homeStripCount,
  resolveHome,
  shownHomeCards,
  type HomeCard,
} from "@/domain/home-arrangement";
import { byRecentActivity } from "@/domain/bookcase";
import { GoalPrompt } from "@/components/goal-prompt";
import { GettingStarted } from "@/components/getting-started";
import { InvitePrompt } from "@/components/invite-prompt";
import { MAKE_IT_YOURS_START } from "@/domain/make-it-yours";
import { inviteClubTarget, showsInvitePrompt } from "@/domain/signup-answers";
import { ReadingNowStrip } from "@/components/reading-now";
import { reviewPart } from "@/domain/reviews";
import { CHEER_EMOJI } from "@/domain/social";
import { CHEERS_PATH } from "@/domain/notifications";
import { AchievementStamp } from "@/components/achievement-stamp";
import { ProgressBar } from "@/components/ui/progress";
import { ACHIEVEMENTS, describe, nearest } from "@/domain/achievements";
import { podium } from "@/domain/competition";
import { Podium } from "@/components/league";
import { loadClubLooks } from "@/lib/club-look";
import { getLeague } from "@/lib/competition";
import {
  getCheersForMe,
  getClubCards,
  getMyAchievements,
  getMyClubs,
  getMyProfile,
  getMyShelf,
  getReadingNow,
} from "@/lib/data";
import { scheduleCoverRefresh } from "@/lib/covers";
import { isGoalSeason } from "@/domain/stats";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { BookMenu } from "@/components/book-menu";
import { firstName, formatCount } from "@/domain/words";

// Room for the cover check that runs after the page is sent (see scheduleCoverRefresh).
export const maxDuration = 60;

export const metadata: Metadata = { title: "Home" };

function partOfDay(timeZone: string, now = new Date()) {
  const h = Number(new Intl.DateTimeFormat("en-US", { timeZone, hour: "numeric", hourCycle: "h23" }).format(now));
  const weekday = new Intl.DateTimeFormat("en-US", { timeZone, weekday: "long" }).format(now);
  const part = h < 5 ? "night" : h < 12 ? "morning" : h < 18 ? "afternoon" : "evening";
  return { weekday, part, greeting: h < 5 ? "Up late" : `Good ${part}` };
}

function Chip({ children, href }: { children: React.ReactNode; href?: string }) {
  const cls = "glass inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-[13px] font-semibold text-ink";
  return href ? (
    <Link href={href} className={`${cls} hover:border-line-strong`}>
      {children}
    </Link>
  ) : (
    <span className={cls}>{children}</span>
  );
}

export default async function HomePage() {
  // Make it yours opens by itself once, from here and not over a link to somewhere else. Somebody
  // still signing up goes to /welcome first (the layout).
  if ((await getMakeItYoursState()) === "due" && (await getMyProfile())?.onboarded_at) redirect(MAKE_IT_YOURS_START);
  const [viewer, supabase, timeZone, cookieStore] = await Promise.all([
    getViewer(),
    createClient(),
    getViewerTimeZone(),
    cookies(),
  ]);
  // New for you renders further down the page; start its query now so it rides with the rest.
  void getMyNotifications(20).catch(() => undefined);
  // Stats are the slowest part, so they load alongside everything else, not after it.
  const when = partOfDay(timeZone);
  const [
    profile,
    clubs,
    clubCards,
    shelf,
    readingNow,
    cheers,
    stats,
    friendships,
    achievements,
    lastWeek,
    invitePrompt,
    arranged,
    clubLooks,
  ] = await Promise.all([
    getMyProfile(),
    getMyClubs(),
    getClubCards(),
    getMyShelf(),
    getReadingNow(),
    getCheersForMe(),
    viewer ? loadReadingStats(supabase, viewer.id, timeZone) : null,
    // For Getting started: a friend, or a request you've sent, counts (same as the iPhone).
    viewer
      ? supabase
          .from("friendships")
          .select("id", { count: "exact", head: true })
          .or(`requester_id.eq.${viewer.id},and(addressee_id.eq.${viewer.id},status.eq.accepted)`)
      : null,
    getMyAchievements(),
    // On Mondays, how last week's friend league ended (nothing unless you're in it).
    when.weekday === "Monday" ? getLeague(1) : null,
    // "Invite a friend or your club": has this reader logged anything, and put the card away?
    viewer ? supabase.rpc("invite_prompt_state").maybeSingle<{ has_logged: boolean; done: boolean }>() : null,
    // Arrange Home: the reader's order and the cards they switched off. The usual Home until
    // they arrange it (and while the columns aren't deployed yet, when this comes back empty).
    viewer
      ? supabase
          .from("user_settings")
          .select("home_order, home_hidden")
          .eq("user_id", viewer.id)
          .maybeSingle<{ home_order: string[]; home_hidden: string[] }>()
      : null,
    // Each club's emblem, for its card (none while the columns aren't deployed yet).
    loadClubLooks(supabase),
  ]);
  // The achievement closest to its next level, for the This week card.
  const almost = nearest(achievements.map(describe), 0.5);
  await scheduleCoverRefresh(supabase, viewer?.id);
  // The book you were last in (read in the app, logged, started) leads, on the iPhone too.
  const reading = byRecentActivity(shelf.filter((e) => e.status === "reading"));
  const upNext = shelf.filter((e) => e.status === "want_to_read").slice(0, 6);
  const [current, ...otherReading] = reading;
  // The club that is on that book too, for its card.
  const bookClub = current ? clubReading(current.book.id, clubCards.values()) : null;
  const bookClubName = clubs.find((c) => c.id === bookClub?.clubId)?.name;
  const myFirstName = profile ? firstName(profile.display_name) : "reader";
  const hasFriend = (friendships?.count ?? 0) > 0;
  // One first-day card at a time: after the first log the invite card stands in for Getting
  // started (its club and friend steps are the same people), which comes back once it's closed.
  const showsInvite =
    !!profile &&
    !!invitePrompt?.data &&
    showsInvitePrompt({
      hasLogged: invitePrompt.data.has_logged,
      done: invitePrompt.data.done,
      hasFriend,
      hasClub: clubs.length > 0,
    });

  // Getting started, while it has a step left and wasn't closed on this device (a cookie, so
  // the page arrives knowing). While it shows, the empty cards that would repeat its steps
  // (add a book, start a club) stay out of the way.
  const gettingStartedClosed = cookieStore.get(GETTING_STARTED_COOKIE)?.value === "1";
  const showsGettingStarted =
    !showsInvite && !gettingStartedClosed && !(shelf.length > 0 && clubs.length > 0 && hasFriend);

  // Arrange Home: each card a reader can move or switch off, or null when it has nothing to
  // show today. The greeting, the news and the first-day card go around them (see homeLead).
  const home = resolveHome(arranged?.data?.home_order, arranged?.data?.home_hidden);
  // With Continue reading switched off, the other card lists every book on the go.
  const currentHidden = home.hidden.includes("current");
  const alsoReading = currentHidden ? reading : otherReading;
  const cards: Record<HomeCard, ReactNode> = {
    league:
      lastWeek && podium(lastWeek.rows).length > 0 ? (
        <Card>
          <CardHeader>
            <CardTitle>Last week&apos;s league</CardTitle>
            <Link href="/friends/league?week=last" className="tap-target text-sm text-ink-muted hover:text-ink">
              Full board →
            </Link>
          </CardHeader>
          <CardBody className="pt-4">
            <Podium league={lastWeek} viewerId={viewer?.id ?? null} />
          </CardBody>
        </Card>
      ) : null,
    friends: readingNow.length > 0 ? <ReadingNowStrip rows={readingNow} /> : null,
    current: current ? (
      <ContinueReading
        entry={current}
        othersReading={otherReading.length}
        estimate={stats?.estimates[current.id]}
        today={stats?.today}
        club={
          bookClub && bookClubName ? (
            <Suspense fallback={<ContinueReadingClubLoading card={bookClub} />}>
              <ContinueReadingClub card={bookClub} clubName={bookClubName} viewer={profile} timeZone={timeZone} />
            </Suspense>
          ) : null
        }
      />
    ) : (
      <Suspense fallback={<Card className="min-h-48 animate-pulse" aria-busy="true" />}>
        <NextReadCard quiet={showsGettingStarted && shelf.length === 0} />
      </Suspense>
    ),
    week: stats ? (
      <Card>
        <CardHeader>
          <CardTitle>This week</CardTitle>
          <Link href="/stats" className="tap-target text-sm text-ink-muted hover:text-ink">
            Stats →
          </Link>
        </CardHeader>
        {/* Beside Continue reading on a wide screen the card is lower, so it doesn't run far past it. */}
        <CardBody className="flex flex-col gap-5 pt-4 min-[800px]:gap-3 min-[800px]:pt-1">
          <p className="text-sm text-ink-muted">
            {streakText(stats.streaks.current, stats.streaks.atRisk, stats.lastSevenDays)}
          </p>
          <WeekBars days={stats.lastSevenDays} today={stats.today} className="min-[800px]:h-26" />
          {/* While the goal card asks about the new year, this one doesn't ask too. */}
          {(stats.yearGoal || !stats.goalPrompt) && (
            <div className="border-t border-line pt-5 min-[800px]:pt-3">
              <ReadingGoal
                year={stats.year.year}
                pace={stats.yearGoal}
                upcoming={stats.goalPrompt ? null : stats.upcomingGoal}
                compact
                link={
                  // Under the goal in the narrow column beside the book, where the line has no room for it.
                  <Link
                    href="/goals"
                    className="tap-target text-sm whitespace-nowrap text-ink-muted hover:text-ink min-[600px]:max-[799px]:order-last"
                  >
                    Your goals →
                  </Link>
                }
              />
            </div>
          )}
          {almost?.next && profile && (
            <Link
              href={`/people/${profile.username}#achievements`}
              className="-mx-2 flex items-center gap-3 rounded-xl border-t border-line px-2 pt-5 hover:bg-surface-sunken min-[800px]:pt-3"
            >
              <AchievementStamp glyph={almost.glyph} tone="locked" size={40} />
              <span className="flex min-w-0 flex-1 flex-col gap-1.5">
                <span className="text-sm text-ink">
                  <span className="font-semibold">Almost there:</span> {almost.name}
                  {almost.levelCount > 1 && almost.level > 0 && `, Level ${almost.level + 1}`}
                </span>
                <span className="truncate text-xs text-ink-muted">
                  {almost.next.goal} · {formatCount(Math.floor(almost.next.value))} of{" "}
                  {formatCount(almost.next.target)}
                </span>
                <ProgressBar value={almost.next.fraction * 100} label={`${almost.name} progress`} className="h-1" />
              </span>
            </Link>
          )}
        </CardBody>
      </Card>
    ) : null,
    // With nothing else on the go the card is left out, as on the iPhone: Continue reading
    // already shows the book (or its own empty card with Add a book).
    also: alsoReading.length === 0 && !currentHidden ? null : (
      <Card>
        <CardHeader>
          <CardTitle>{currentHidden ? "Reading" : "Also reading"}</CardTitle>
          <ButtonLink href="/search" variant="ghost" edge="end" size="sm">
            Add
          </ButtonLink>
        </CardHeader>
        <CardBody className="pt-2">
          {alsoReading.length === 0 ? (
            <p className="py-3 text-sm text-ink-muted">Nothing on the go. Add what you&apos;re reading now.</p>
          ) : (
            <ul className="flex flex-col divide-y divide-line">
              {alsoReading.map((entry) => (
                <li key={entry.id}>
                  <BookMenu bookId={entry.book.id} title={entry.book.title} compact>
                    <ShelfItem entry={entry} estimate={stats?.estimates[entry.id]} today={stats?.today} />
                  </BookMenu>
                </li>
              ))}
            </ul>
          )}
        </CardBody>
      </Card>
    ),
    clubs:
      clubs.length === 0 ? (
        showsGettingStarted ? null : (
        <Card>
          <CardHeader>
            <CardTitle>Your clubs</CardTitle>
            <ButtonLink href="/clubs/new" variant="secondary" size="sm">
              New club
            </ButtonLink>
          </CardHeader>
          <CardBody className="pt-3">
            <EmptyState
              title="No clubs yet"
              action={
                <ButtonLink href="/clubs/new" size="sm">
                  Start a club
                </ButtonLink>
              }
            >
              Start one for your friends, or open an invite link someone sent you.
            </EmptyState>
          </CardBody>
        </Card>
        )
      ) : (
        // The same cards as the Clubs page: the current read, your place and the club's, what's new.
        <section aria-labelledby="your-clubs" className="flex flex-col gap-4">
          <div className="flex items-baseline justify-between">
            <h2 id="your-clubs" className="font-display text-xl font-semibold">
              Your clubs
            </h2>
            <Link href="/clubs" className="tap-target text-sm text-ink-muted hover:text-ink">
              {clubs.length > HOME_CLUB_CARDS ? `See all ${clubs.length} →` : "Clubs →"}
            </Link>
          </div>
          <ul className="flex flex-col gap-4">
            {clubs.slice(0, HOME_CLUB_CARDS).map((club) => (
              <li key={club.id}>
                <ClubCardView club={club} card={clubCards.get(club.id)} look={clubLooks.get(club.id)} timeZone={timeZone} />
              </li>
            ))}
          </ul>
        </section>
      ),
    next:
      upNext.length > 0 ? (
        <section aria-labelledby="up-next" className="flex flex-col gap-4">
          <div className="flex items-baseline justify-between">
            <h2 id="up-next" className="font-display text-xl font-semibold">
              Up next
            </h2>
            <Link href="/shelf" className="tap-target text-sm text-ink-muted hover:text-ink">
              Library →
            </Link>
          </div>
          <ul className="grid grid-cols-3 gap-4 sm:grid-cols-6">
            {upNext.map((e) => (
              <li key={e.id}>
                <BookMenu bookId={e.book.id} title={e.book.title}>
                  <Link href={`/books/${e.book.id}`} className="group flex flex-col gap-2">
                    <MorphCover
                      bookId={e.book.id}
                      title={e.book.title}
                      authors={e.book.authors}
                      src={e.book.cover_url}
                      className="w-full transition-transform group-hover:-translate-y-1"
                    />
                    <span className="line-clamp-2 text-sm text-ink-muted group-hover:text-ink">{e.book.title}</span>
                  </Link>
                </BookMenu>
              </li>
            ))}
          </ul>
        </section>
      ) : null,
  };
  const shown = shownHomeCards(home).filter((k) => cards[k] != null);
  // With the book first it sits right under the greeting, ahead of the news. With another card
  // first, the news stay on top and the first-day card comes after the short strips.
  const lead = homeLead(shown);
  const strips = homeStripCount(shown);

  const cheersLine = cheers.length > 0 && (
    <ClearableCheers>
      <ul aria-label="Cheers for you" className="flex flex-col gap-1 text-sm text-ink-muted">
        {cheers.slice(0, 3).map((c) => (
          // The whole line opens Social's Friend activity, with every cheer you've had lately.
          <li key={c.id}>
            <Link
              href={CHEERS_PATH}
              className="group block rounded-sm hover:text-ink focus-visible:outline-2 focus-visible:outline-accent"
            >
              <span aria-hidden>{CHEER_EMOJI[c.emoji]}</span>{" "}
              <span className="font-semibold text-ink group-hover:text-accent">
                {firstName(c.from!.display_name)}
              </span>{" "}
              cheered{" "}
              {c.event?.book ? (
                <>
                  your {c.event.percent >= 100 ? "finish of" : "progress in"}{" "}
                  <span className="font-medium text-ink">{c.event.book.title}</span>
                </>
              ) : c.copy?.book ? (
                <>
                  your {reviewPart(c.copy)} of <span className="font-medium text-ink">{c.copy.book.title}</span>
                </>
              ) : c.shelf ? (
                <>
                  your shelf <span className="font-medium text-ink">{c.shelf.name}</span>
                </>
              ) : c.achievement ? (
                <>
                  your{" "}
                  <span className="font-medium text-ink">{ACHIEVEMENTS[c.achievement.key]?.name ?? "achievement"}</span>{" "}
                  stamp
                </>
              ) : (
                "your reading"
              )}
            </Link>
          </li>
        ))}
      </ul>
    </ClearableCheers>
  );
  // The goal card shows by itself whether it has anything to ask (GoalPrompt), so the goal that was
  // just set on it can stay there. An issue of a comic doesn't count toward a goal in books.
  const goalYear = stats?.upcomingGoal?.year ?? stats?.year.year;
  const goalCard = stats && goalYear && shelf.length > 0 && isGoalSeason(stats.today) && (
    <GoalPrompt
      key={goalYear}
      year={goalYear}
      startsLater={goalYear > stats.year.year}
      asks={stats.goalPrompt === goalYear}
      goal={stats.upcomingGoal ? stats.upcomingGoal.goal : stats.yearGoal}
      lastYear={stats.finishedLastYear}
      finished={goalYear > stats.year.year ? 0 : stats.year.booksFinished}
      book={current && current.book.comic_kind !== "issue" ? { title: current.book.title, percent: current.progress_percent } : null}
    />
  );
  // One card that asks something at a time: at New Year the goal comes first (see goalPromptYear),
  // and the first-day cards are back once it's set or closed.
  const firstDay =
    stats?.goalPrompt ? null : showsInvite && profile ? (
      <InvitePrompt
        username={profile.username}
        club={inviteClubTarget(clubs.map((c) => ({ id: c.id, role: c.role, memberCount: c.member_count })))}
      />
    ) : (
      <GettingStarted
        hasBook={shelf.length > 0}
        hasClub={clubs.length > 0}
        hasFriend={hasFriend}
        closed={gettingStartedClosed}
      />
    );
  const row = (keys: HomeCard[]) =>
    keys.length === 1 ? (
      <Fragment key={keys[0]}>{cards[keys[0]]}</Fragment>
    ) : (
      // Two cards to a row from 600px: the unfolded iPhone Duo is about 626px wide in a browser.
      <div
        key={keys.join("-")}
        className={`grid grid-cols-1 gap-6 min-[600px]:grid-cols-2 ${
          // The book you're in gets the wider half on a big screen.
          keys[0] === "current" ? "lg:grid-cols-[1.5fr_1fr]" : keys[1] === "current" ? "lg:grid-cols-[1fr_1.5fr]" : ""
        }`}
      >
        {keys.map((k) => (
          <Fragment key={k}>{cards[k]}</Fragment>
        ))}
      </div>
    );

  return (
    <div className="flex flex-col gap-10">
      <CurrentReadsBackdrop />
      <header className="flex flex-col gap-4">
        <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">
          {when.weekday} {when.part}
        </p>
        <h1 className="font-display text-5xl font-semibold tracking-tight text-balance text-ink sm:text-6xl">
          {when.greeting}, <em className="font-normal">{myFirstName}.</em>
        </h1>
        {/* Today's goal only: the streak, the yearly goal and the week's pages are on the This week card. */}
        {stats && (
          <div className="flex flex-wrap gap-2">
            <Chip href="/goals">
              <RingStack rings={stats.rings} size={20} stroke={3} />
              {stats.rings[0].caption} today
            </Chip>
          </div>
        )}
        {!lead && cheersLine}
      </header>

      {lead ? (
        // The book, then the news and the short strips under it. Beside them, where two cards
        // fit, the next card keeps its own height (it used to stretch the book's card to match).
        <div
          className={
            lead.side ? "grid grid-cols-1 items-start gap-6 min-[600px]:grid-cols-2 lg:grid-cols-[1.5fr_1fr]" : undefined
          }
        >
          <div className="flex min-w-0 flex-col gap-6">
            {/* Between books (or before the first one) the first-day steps lead. */}
            {!current && goalCard}
            {!current && firstDay}
            {cards.current}
            {current && goalCard}
            {cheersLine}
            <NewForYou skipCheers={cheers.length > 0} />
            {lead.strips.map((k) => (
              <Fragment key={k}>{cards[k]}</Fragment>
            ))}
            {current && firstDay}
          </div>
          {lead.side && cards[lead.side]}
        </div>
      ) : (
        <>
          <NewForYou skipCheers={cheers.length > 0} />
          {shown.slice(0, strips).map((k) => (
            <Fragment key={k}>{cards[k]}</Fragment>
          ))}
          {goalCard}
          {firstDay}
        </>
      )}

      {homeRows(lead ? lead.rest : shown.slice(strips)).map(row)}

      <p className="text-center">
        <Link href="/home/arrange" className="tap-target text-sm text-ink-muted hover:text-ink">
          Arrange Home
        </Link>
      </p>
    </div>
  );
}

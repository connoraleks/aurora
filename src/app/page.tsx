import type { ReactNode } from "react";
import Link from "next/link";
import { Wordmark } from "@/components/brand";
import { AppShot } from "@/components/showcase/phone";
import { NotificationsScene, WidgetsScene } from "@/components/showcase/scenes";
import { ButtonLink } from "@/components/ui/button";
import { APP_STORE_URL } from "@/domain/site";
import { cn } from "@/lib/cn";

/*
 * The signed-out home: a showcase of the app, illustrated with concept art drawn from the
 * app's own components (src/components/showcase). Signed-in readers are sent to /home by proxy.ts.
 */

const formats = [
  { name: "Paperback & hardcover", how: "Log the page you’re on.", icon: "M4 5.5C6.5 4 9.5 4 12 5.5c2.5-1.5 5.5-1.5 8 0V19c-2.5-1.5-5.5-1.5-8 0-2.5-1.5-5.5-1.5-8 0zM12 5.5V19" },
  { name: "Ebooks", how: "Kindle, Kobo, Apple Books: log a percent or read in our iPhone reader.", icon: "M7 3h10a1.5 1.5 0 0 1 1.5 1.5v15A1.5 1.5 0 0 1 17 21H7a1.5 1.5 0 0 1-1.5-1.5v-15A1.5 1.5 0 0 1 7 3zM9 7h6M9 10h6M9 13h4" },
  { name: "Audiobooks", how: "Log hours and minutes or the chapter. It lines up with page readers.", icon: "M4 15v-3a8 8 0 0 1 16 0v3M4 15a2 2 0 0 1 2-2h1v7H6a2 2 0 0 1-2-2zM20 15a2 2 0 0 0-2-2h-1v7h1a2 2 0 0 0 2-2z" },
  { name: "Comics & graphic novels", how: "Track single issues and collected volumes, and catch up on a run in one go.", icon: "M4 4h16v16H4zM4 11h9M13 4v16M13 14h7" },
];

const extras = [
  { title: "Friends and cheers", body: "See who’s reading right now and send a cheer. Profiles, shelves and reviews, with block and report built in." },
  { title: "Bring your library", body: "Import your history from Goodreads, StoryGraph or Hardcover, so your shelves and stats start full." },
  { title: "Shelves your way", body: "Reading, up next, finished, plus your own shelves. Drag books between them to keep things tidy." },
  { title: "Find the next one", body: "Suggestions from what you and your friends love, and a club wishlist that shows what everyone wants to read." },
];

function Eyebrow({ children }: { children: ReactNode }) {
  return <p className="text-aurora text-xs font-semibold tracking-[0.16em] uppercase">{children}</p>;
}

function Feature({
  id,
  eyebrow,
  title,
  body,
  points,
  art,
  flip = false,
}: {
  id: string;
  eyebrow: string;
  title: ReactNode;
  body: string;
  points: string[];
  art: ReactNode;
  flip?: boolean;
}) {
  return (
    <section id={id} className="grid grid-cols-1 scroll-mt-8 items-center gap-10 md:grid-cols-2 md:gap-16">
      <div className={cn("flex flex-col gap-5", flip && "md:order-2")}>
        <Eyebrow>{eyebrow}</Eyebrow>
        <h2 className="font-display text-3xl leading-tight font-semibold tracking-tight text-balance sm:text-4xl">{title}</h2>
        <p className="text-lg text-ink-muted">{body}</p>
        <ul className="flex flex-col gap-2.5">
          {points.map((p) => (
            <li key={p} className="flex gap-3 text-[15px] text-ink">
              <span aria-hidden className="mt-2 size-1.5 shrink-0 rounded-full bg-accent" />
              {p}
            </li>
          ))}
        </ul>
      </div>
      <div className={cn("flex justify-center", flip && "md:order-1")}>{art}</div>
    </section>
  );
}

export default async function Landing({ searchParams }: PageProps<"/">) {
  const { account } = await searchParams;
  return (
    <div className="mx-auto flex min-h-dvh max-w-6xl flex-col overflow-x-clip px-5 sm:px-8">
      {account === "deleted" && (
        <p role="status" className="glass mt-6 rounded-2xl px-5 py-3 text-sm text-ink">
          Your account has been deleted. Thanks for reading with us.
        </p>
      )}
      <header className="flex items-center justify-between gap-4 py-6">
        <Wordmark />
        <nav aria-label="Showcase" className="flex items-center gap-1 sm:gap-2">
          <Link href="#features" className="hidden rounded-full px-3 py-1.5 text-sm text-ink-muted hover:text-ink sm:inline-block">
            Features
          </Link>
          <Link href="#iphone" className="hidden rounded-full px-3 py-1.5 text-sm text-ink-muted hover:text-ink sm:inline-block">
            iPhone
          </Link>
          <ButtonLink href="/sign-in" variant="secondary" size="sm">
            Sign in
          </ButtonLink>
        </nav>
      </header>

      <main id="main" tabIndex={-1} className="flex flex-col gap-28 pt-8 pb-24 sm:gap-36">
        {/* Hero */}
        <section className="grid grid-cols-1 items-center gap-12 lg:grid-cols-[1.05fr_1fr]">
          <div className="flex flex-col gap-6">
            <Eyebrow>For book clubs and reading friends</Eyebrow>
            <h1 className="font-display text-5xl leading-[1.03] font-semibold tracking-tight text-balance sm:text-6xl lg:text-7xl">
              Read together, <em className="font-normal">wherever</em> you&rsquo;re reading.
            </h1>
            <p className="max-w-xl text-lg text-ink-muted">
              Book Worms keeps your club in step. Everyone&rsquo;s progress in one place, whether they read on paper,
              a Kindle or in their ears. Discussion that never spoils the ending. Meetings that actually happen.
            </p>
            <div className="flex flex-wrap items-center gap-3">
              <ButtonLink href="/sign-in" size="lg">
                Get started
              </ButtonLink>
              <ButtonLink href="#features" variant="secondary" size="lg">
                See what it does
              </ButtonLink>
            </div>
            <p className="text-sm text-ink-faint">
              On the web and on iPhone:{" "}
              <a href={APP_STORE_URL} className="text-ink-muted underline underline-offset-4 hover:text-ink">
                get the app on the App Store
              </a>
              .
            </p>
          </div>
          <div className="relative flex min-h-[34rem] justify-center sm:min-h-[38rem] lg:justify-start">
            <span aria-hidden className="absolute top-1/4 left-1/2 size-80 -translate-x-1/2 rounded-full bg-aurora opacity-25 blur-3xl" />
            <AppShot
              name="iphone-home-night"
              video="iphone-home"
              priority
              alt="The Book Worms home screen on iPhone: a greeting, friends reading now, and The Lantern Keeper to continue at 42 percent."
              className="relative z-10 -rotate-2"
            />
            <AppShot
              name="iphone-club-night"
              alt="A club page on iPhone: this month's book and a race line showing where every member is."
              className="absolute top-16 right-0 hidden rotate-3 opacity-90 lg:block"
            />
          </div>
        </section>

        {/* Formats */}
        <section aria-labelledby="formats" className="flex flex-col gap-8">
          <div className="flex max-w-2xl flex-col gap-4">
            <Eyebrow>Every format counts</Eyebrow>
            <h2 id="formats" className="font-display text-3xl leading-tight font-semibold tracking-tight sm:text-4xl">
              Read it however you like. It all lines up.
            </h2>
          </div>
          <div className="grid grid-cols-2 gap-3 sm:gap-4 lg:grid-cols-4">
            {formats.map((f) => (
              <div key={f.name} className="glass flex flex-col gap-3 rounded-2xl p-4 sm:p-5">
                <span className="flex size-11 items-center justify-center rounded-xl bg-accent-soft text-accent">
                  <svg viewBox="0 0 24 24" className="size-6" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round" strokeLinecap="round" aria-hidden>
                    <path d={f.icon} />
                  </svg>
                </span>
                <h3 className="font-display text-base font-semibold sm:text-lg">{f.name}</h3>
                <p className="text-sm text-ink-muted">{f.how}</p>
              </div>
            ))}
          </div>
        </section>

        <div id="features" className="flex scroll-mt-8 flex-col gap-28 sm:gap-36">
          <Feature
            id="logging"
            eyebrow="Progress"
            title={<>One tap to log. One sheet for every format.</>}
            body="Pages, percent, listening time or chapter: the same simple sheet for every book. Audiobook chapters line up with page counts, so a listener and a reader can see exactly where the other is."
            points={["Quick +10, +25 and +50 page buttons", "Time left in the chapter and the book", "A daily goal where listening counts as the pages you heard"]}
            art={<AppShot name="iphone-log-night" video="iphone-log" alt="Logging progress on iPhone: switching to pages, adding ten pages twice and saving, and Home moves from 42 to 47 percent." />}
          />
          <Feature
            id="spoilers"
            flip
            eyebrow="Spoiler-safe"
            title={<>Talk about the book without ruining it.</>}
            body="Every comment is pinned to where its writer was in the book. You only ever see the ones up to your page, and the rest unlock as you catch up."
            points={["Threads by chapter, pinned to progress", "Works the same for listeners and readers", "Turn the shield off once you’ve finished"]}
            art={<AppShot name="iphone-discussion-night" alt="Club discussion on iPhone showing comments up to 42 percent, with four comments further ahead locked until you keep reading." />}
          />
          <Feature
            id="clubs"
            eyebrow="Clubs"
            title={<>Meetings that happen. Picks everyone voted for.</>}
            body="Set the date and how far to read, see who’s coming, and add it to your calendar. When it’s time to choose, everyone ranks the shortlist and the club wishlist shows what you all want to read."
            points={["RSVPs, reminders and calendar invites", "Ranked-choice votes and quick polls", "A race line of where every member is"]}
            art={<AppShot name="iphone-club-more-night" alt="A club page on iPhone: the next meeting with Going, Maybe and Can’t make it, the vote for the next book, and a poll." />}
          />
          <Feature
            id="stats"
            flip
            eyebrow="Streaks & goals"
            title={<>Watch your reading add up.</>}
            body="Daily rings, a reading streak, a yearly goal and a shelf of everything you finished. Earn achievement stamps as you go, and see how you stack up with friends."
            points={["Today, this week and streak rings", "Yearly goal with your covers on the shelf", "Achievements and friendly competition"]}
            art={<AppShot name="iphone-stats-night" alt="Stats on iPhone: daily rings, a 12-day streak, 27 books this year and pages read over the last seven days." />}
          />
        </div>

        {/* iPhone */}
        <section id="iphone" className="flex scroll-mt-8 flex-col gap-12">
          <div className="flex max-w-2xl flex-col gap-4">
            <Eyebrow>On iPhone</Eyebrow>
            <h2 className="font-display text-3xl leading-tight font-semibold tracking-tight text-balance sm:text-4xl">
              Everything from the web, plus a reader of its own.
            </h2>
            <p className="text-lg text-ink-muted">
              The iPhone app does everything the website does. It adds a native ereader for your own EPUBs with a real
              page curl, widgets for your Home Screen and notifications that keep the club on track.
            </p>
          </div>
          {/* Focusable so the keyboard can scroll the strip sideways on phones. */}
          <div
            tabIndex={0}
            role="group"
            aria-label="What the iPhone app adds"
            className="-mx-5 flex snap-x snap-mandatory gap-6 overflow-x-auto px-5 pb-4 sm:-mx-8 sm:px-8 lg:mx-0 lg:grid lg:grid-cols-3 lg:overflow-visible lg:px-0"
          >
            {[
              { art: <AppShot name="iphone-reader-night" video="iphone-reader" alt="The iPhone reader turning three pages of a novel with a page curl." />, title: "Your own reader", body: "Open your EPUBs with a real page turn, typography you control and progress that logs itself." },
              { art: <WidgetsScene />, title: "Widgets", body: "Log pages with a tap from the Home Screen, close your rings and keep the streak alive." },
              { art: <NotificationsScene />, title: "Notifications", body: "Meeting reminders, cheers from friends and vote results, on your phone or in your inbox." },
            ].map((c) => (
              <div key={c.title} className="flex snap-center flex-col items-center gap-5 text-center">
                {c.art}
                <div className="flex max-w-xs flex-col gap-1.5">
                  <h3 className="font-display text-xl font-semibold">{c.title}</h3>
                  <p className="text-sm text-ink-muted">{c.body}</p>
                </div>
              </div>
            ))}
          </div>
        </section>

        {/* Get the iPhone app (App Store) */}
        <section id="get-the-app" aria-labelledby="get-the-app-title" className="glass grid grid-cols-1 scroll-mt-8 gap-8 rounded-[2rem] p-6 sm:p-10 md:grid-cols-[1fr_1.1fr] md:items-center">
          <div className="flex flex-col gap-4">
            <Eyebrow>On the App Store</Eyebrow>
            <h2 id="get-the-app-title" className="font-display text-3xl leading-tight font-semibold tracking-tight text-balance sm:text-4xl">
              Get the iPhone app
            </h2>
            <p className="text-lg text-ink-muted">
              Book Worms is free to download on the App Store. Sign in with the same account you use on this
              website and everything is already there.
            </p>
            <div className="flex flex-wrap gap-3">
              <ButtonLink href={APP_STORE_URL} size="lg">
                Get it on the App Store
              </ButtonLink>
            </div>
            <p className="text-sm text-ink-faint">For iPhone. On a computer, open this page on your phone instead.</p>
          </div>
          <ol className="flex flex-col gap-3">
            {[
              { title: "Download Book Worms", body: "Get it from the App Store on your iPhone.", href: APP_STORE_URL, link: "Open Book Worms in the App Store" },
              { title: "Sign in", body: "Use the account you made here, or sign up in the app. Your shelves, clubs and progress come with you." },
              { title: "Join your club", body: "Tap an invite link from a friend and it opens straight in the app." },
            ].map((step, i) => (
              <li key={step.title} className="flex gap-4 rounded-2xl border border-line bg-surface p-4">
                <span className="flex size-8 shrink-0 items-center justify-center rounded-full bg-primary font-display text-sm font-semibold text-primary-ink">
                  {i + 1}
                </span>
                <div className="flex flex-col gap-1">
                  <h3 className="font-semibold text-ink">{step.title}</h3>
                  <p className="text-sm text-ink-muted">{step.body}</p>
                  {"href" in step && (
                    <a href={step.href} className="text-sm font-semibold text-accent underline-offset-4 hover:underline">
                      {step.link}
                    </a>
                  )}
                </div>
              </li>
            ))}
          </ol>
        </section>

        {/* Everything else */}
        <section aria-labelledby="more" className="flex flex-col gap-8">
          <h2 id="more" className="font-display text-3xl leading-tight font-semibold tracking-tight sm:text-4xl">
            And the little things.
          </h2>
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            {extras.map((e) => (
              <div key={e.title} className="glass flex flex-col gap-2 rounded-2xl p-6">
                <h3 className="font-display text-lg font-semibold">{e.title}</h3>
                <p className="text-sm text-ink-muted">{e.body}</p>
              </div>
            ))}
          </div>
        </section>

        {/* Closing call */}
        <section className="glass relative flex flex-col items-center gap-6 overflow-hidden rounded-[2rem] px-6 py-16 text-center">
          <span aria-hidden className="absolute -top-24 left-1/2 h-48 w-[36rem] -translate-x-1/2 rounded-full bg-aurora opacity-30 blur-3xl" />
          <h2 className="relative max-w-2xl font-display text-4xl leading-tight font-semibold tracking-tight text-balance sm:text-5xl">
            Start your club&rsquo;s next chapter.
          </h2>
          <p className="relative max-w-lg text-lg text-ink-muted">
            Private clubs, every format, and your book files never leave your device.
          </p>
          <div className="relative flex flex-wrap justify-center gap-3">
            <ButtonLink href="/sign-in" size="lg">
              Get started
            </ButtonLink>
            <ButtonLink href={APP_STORE_URL} variant="secondary" size="lg">
              Get the iPhone app
            </ButtonLink>
          </div>
        </section>
      </main>

      <footer className="flex flex-wrap justify-between gap-3 border-t border-line py-8 text-sm text-ink-faint">
        <span>Book Worms never stores or shares book files. iPhone screens show the real app with sample data; widgets and notifications are illustrations.</span>
        <span className="flex gap-4">
          <Link href="/support" className="underline-offset-4 hover:underline">
            Support
          </Link>
          <Link href="/terms" className="underline-offset-4 hover:underline">
            Terms
          </Link>
          <Link href="/privacy" className="underline-offset-4 hover:underline">
            Privacy
          </Link>
        </span>
      </footer>
    </div>
  );
}

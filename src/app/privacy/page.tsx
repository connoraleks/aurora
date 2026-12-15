import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage, LegalSection as Section, MailLink } from "@/components/legal";
import { SUPPORT_EMAIL } from "@/domain/site";

export const metadata: Metadata = { title: "Privacy" };

const updated = "December 14, 2026";

/** Plain-language privacy policy, linked from the landing page, the App Store and Google/Apple sign-in setup. */
export default function PrivacyPage() {
  return (
    <LegalPage title="Privacy" updated={updated}>
      <Section title="The short version">
        Book Worms is a small app for book clubs and reading friends. We keep what the app needs to work, we
        don&rsquo;t sell it, we don&rsquo;t show ads, we don&rsquo;t track you across other apps or websites, and you
        can delete your account at any time.
      </Section>

      <Section title="What we keep">
        <ul className="list-disc space-y-1 pl-5">
          <li>Your email address, and your password if you set one (stored only as a secure hash).</li>
          <li>Your profile: display name, username, bio and photo.</li>
          <li>
            Your reading: books in your library, progress, reading sessions, goals, ratings and reviews, and any
            cover photo you upload for a book.
          </li>
          <li>
            Quotes you save from a book, with your note and where the passage is. Each quote is a short passage you
            chose, never the book itself.
          </li>
          <li>Club activity: clubs you join, comments, reactions, votes, polls and meetings.</li>
          <li>Friends and cheers, plus anyone you block or report.</li>
          <li>Your settings, including your time zone (so meeting times read correctly).</li>
          <li>If you turn on notifications on your iPhone, a token that lets us send them to that device.</li>
          <li>
            Feedback you send from Settings, with the screen you were on, the app version and the kind of device or
            browser, so we can find the problem.
          </li>
        </ul>
      </Section>

      <Section title="What we don't keep">
        Book files stay on your device. Ebooks and comics you open in the iPhone app are never uploaded, and we never
        share book files between people. Highlights and notes you make in the reader stay on your device, unless you choose to save a
        passage as a quote. Story
        recaps and questions about a book run on your iPhone with Apple Intelligence; the book&rsquo;s text is not
        sent to us or to anyone else. Screenshots you use to log audiobook progress are read on your device and are
        not uploaded.
      </Section>

      <Section title="Sign in with Apple or Google">
        If you use Apple or Google to sign in, we receive your name and email address from them (Apple may give us
        a private relay address instead). We use it only to sign you in and fill in your profile.
      </Section>

      <Section title="Who can see what">
        Friends and members of your clubs can see your profile, what you&rsquo;re reading and your progress; you can
        narrow that in <Link href="/settings#privacy" className="underline underline-offset-4">Settings → Privacy</Link>.
        Quotes you save are shown to the same people unless you mark a quote &ldquo;Only me&rdquo;. Discussion and
        quotes are hidden from members who haven&rsquo;t reached that point in the book. People you block
        can&rsquo;t see you. If someone reports something you posted, the people who run Book Worms can see it in
        order to review the report.
      </Section>

      <Section title="Notifications and email">
        We email you sign-in codes, and, if you leave them on, notifications about replies, meetings and friend
        requests. Push notifications go through Apple. You choose which ones you get in{" "}
        <Link href="/settings#notifications" className="underline underline-offset-4">Settings → Notifications</Link>.
      </Section>

      <Section title="Usage stats">
        To learn which parts of the app are hard to use, the app counts anonymous events such as &ldquo;a screen was
        opened&rdquo;, &ldquo;progress was logged&rdquo; or &ldquo;a club was joined&rdquo;, with the platform,
        app version and a few facts about the device (its screen layout, light or dark theme, text size, model and
        system version). Each event carries a one-way scrambled code instead of your account, so we can tell how many
        people did something but not who. Never your name, email, books, clubs or anything you type. The counts go
        to TelemetryDeck and are not used for ads or shared with anyone else. You can switch them off in{" "}
        <Link href="/settings#feedback" className="underline underline-offset-4">Settings → Help improve Book Worms</Link>
        , on the website or in the iPhone app: one switch covers both.
      </Section>

      <Section title="Services we use">
        <ul className="list-disc space-y-1 pl-5">
          <li>Supabase stores the database, profile photos and cover photos you upload, and handles sign-in.</li>
          <li>Vercel hosts the website.</li>
          <li>Resend delivers our emails.</li>
          <li>Apple delivers push notifications to your iPhone.</li>
          <li>TelemetryDeck receives the anonymous usage counts described above.</li>
          <li>
            Anthropic (the maker of Claude) writes the weekly &ldquo;Picked for you&rdquo; list in Discover. To do
            that it receives the titles and authors on your shelves, your ratings and moods for them, and the picks
            you turned down. It isn&rsquo;t sent your name, email or anything else about you.
          </li>
          <li>
            Open Library, Google Books, Hardcover, Metron and Audnexus receive the words you type when you search
            for a book, comic or audiobook, so they can send back matching titles. They aren&rsquo;t told who you are.
          </li>
          <li>
            If you import from Goodreads, StoryGraph or Hardcover, the export file you choose is read to add your
            books and is not stored. We never ask for your password or an API key for those sites.
          </li>
          <li>
            When you open a store from a book&rsquo;s &ldquo;Get a copy&rdquo; card, you leave Book Worms. Some of
            those links go through the store&rsquo;s referral program (Bookshop.org, Kobo through Rakuten, Libro.fm
            through Awin, Apple, Amazon), which may set its own cookie to credit the sale. The link says nothing
            about who you are, and we aren&rsquo;t told what you buy.
          </li>
        </ul>
        These services process data only to provide their part of the app.
      </Section>

      <Section title="Your data">
        You can download everything in your account from{" "}
        <Link href="/settings#account" className="underline underline-offset-4">Settings → Account</Link>.
      </Section>

      <Section title="Deleting your account">
        Go to <Link href="/settings#account" className="underline underline-offset-4">Settings → Account</Link> and
        choose Delete account (in the iPhone app: your photo → Settings → Delete account). Your profile, library and
        progress are removed, and comments you left in clubs are no longer linked to you. You can also ask us to do
        it by email.
      </Section>

      <Section title="Children">Book Worms is not meant for children under 13.</Section>

      <Section title="Changes">If this policy changes, we&rsquo;ll update the date at the top of this page.</Section>

      <Section title="Contact">
        Questions about your data: <MailLink email={SUPPORT_EMAIL} />.
      </Section>
    </LegalPage>
  );
}

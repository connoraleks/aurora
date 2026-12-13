import type { Metadata } from "next";
import Link from "next/link";
import { Wordmark } from "@/components/brand";

export const metadata: Metadata = { title: "Privacy" };

const updated = "December 10, 2026";

/** Plain-language privacy policy, linked from the landing page and Google/Apple sign-in setup. */
export default function PrivacyPage() {
  return (
    <div className="mx-auto flex min-h-dvh max-w-2xl flex-col gap-10 px-6 py-10">
      <header>
        <Wordmark />
      </header>
      <main className="flex flex-col gap-8 text-ink">
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-4xl font-semibold tracking-tight">Privacy</h1>
          <p className="text-ink-muted">Last updated {updated}</p>
        </div>

        <Section title="The short version">
          Book Worms is a small app for book clubs and reading friends. We keep what the app needs to work, we
          don&rsquo;t sell it, we don&rsquo;t show ads, and you can delete your account at any time.
        </Section>

        <Section title="What we keep">
          <ul className="list-disc space-y-1 pl-5">
            <li>Your email address, and your password if you set one (stored only as a secure hash).</li>
            <li>Your profile: display name, username, bio and photo.</li>
            <li>Your reading: books in your library, progress, reading sessions, goals, ratings and reviews.</li>
            <li>Club activity: clubs you join, comments, votes, polls and meetings.</li>
            <li>Friends, plus anyone you block or report.</li>
          </ul>
        </Section>

        <Section title="What we don't keep">
          Book files stay on your device. Ebooks you open in the iPhone app are never uploaded, and we never share
          book files between people. Highlights and notes you make in the reader stay on your device.
        </Section>

        <Section title="Sign in with Apple or Google">
          If you use Apple or Google to sign in, we receive your name and email address from them (Apple may give us
          a private relay address instead). We use it only to sign you in and fill in your profile.
        </Section>

        <Section title="Who can see what">
          Friends and members of your clubs can see your profile, what you&rsquo;re reading and your progress.
          Discussion is hidden from members who haven&rsquo;t reached that point in the book. People you block
          can&rsquo;t see you.
        </Section>

        <Section title="Services we use">
          <ul className="list-disc space-y-1 pl-5">
            <li>Supabase stores the database and handles sign-in.</li>
            <li>Vercel hosts the website.</li>
            <li>Resend delivers sign-in emails.</li>
            <li>Open Library and Google Books receive the search terms you type when you look up a book.</li>
          </ul>
          These services process data only to provide their part of the app.
        </Section>

        <Section title="Deleting your account">
          Go to <Link href="/settings#account" className="underline underline-offset-4">Settings → Account</Link> and
          choose Delete account. Your profile, library and progress are removed, and comments you left in clubs are no
          longer linked to you.
        </Section>

        <Section title="Children">Book Worms is not meant for children under 13.</Section>

        <Section title="Changes">If this policy changes, we&rsquo;ll update the date at the top of this page.</Section>
      </main>
      <footer className="pb-6 text-sm text-ink-muted">
        <Link href="/" className="underline underline-offset-4">
          Back to Book Worms
        </Link>
      </footer>
    </div>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="flex flex-col gap-2 leading-relaxed">
      <h2 className="font-display text-xl font-semibold">{title}</h2>
      <div className="text-ink-muted">{children}</div>
    </section>
  );
}

import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage, LegalSection as Section, MailLink } from "@/components/legal";
import { AMAZON_DISCLOSURE } from "@/domain/referrals";
import { DATA_CREDITS, SUPPORT_EMAIL } from "@/domain/site";

export const metadata: Metadata = { title: "Support" };

/** Help and contact. This is the Support URL on the App Store. */
export default function SupportPage() {
  return (
    <LegalPage title="Support">
      <Section title="Get in touch">
        Email <MailLink email={SUPPORT_EMAIL} /> with questions, problems or ideas. A person reads every message.
      </Section>

      <Section title="Report something">
        To report a person, club, comment or meeting, use Report in its menu inside the app. Reports are reviewed
        within 24 hours. You can also block anyone from their profile. If you can&rsquo;t get to the app, email us.
      </Section>

      <Section title="Common questions">
        <dl className="flex flex-col gap-4">
          <Faq q="How do I sign in?">
            With Apple, Google, or your email. With email we send a 6-digit code; you can add a password afterwards
            so you don&rsquo;t need a code next time.
          </Faq>
          <Faq q="How do I join my friends' club?">
            Ask them for the club&rsquo;s invite link and open it, or enter the invite code in Social, under Clubs.
          </Faq>
          <Faq q="Can I log books I read on Kindle, Audible or paper?">
            Yes. Add the book to your library and log pages, percent, chapters or audiobook time, however you read.
          </Faq>
          <Faq q="Can I log Audible listening without typing in the time?">
            Yes, on iPhone: take a screenshot of Audible&rsquo;s player and share it to Book Worms. See{" "}
            <Link href="/audible" className="underline underline-offset-4">Log Audible from a screenshot</Link> for
            the steps.
          </Faq>
          <Faq id="book-files" q="Where do my ebook files go?">
            Never to us. Files you open in the iPhone app stay on your phone. From version 1.4 you can also keep your
            ebooks and comics in your own iCloud, so they&rsquo;re on every iPhone and iPad you use: say yes when the app
            asks, or turn it on in Settings under Where your books live. They sit in the Book Worms folder in iCloud Drive, which
            you can also open at{" "}
            <a href="https://www.icloud.com/iclouddrive" className="underline underline-offset-4">iCloud.com</a>, and they
            count toward your iCloud storage. Audiobooks stay on the phone.
          </Faq>
          <Faq id="home-server" q="Can I open books from my own server, Dropbox or Google Drive?">
            Yes, in the iPhone app from version 1.4: Settings, then Where your books live. A home server running{" "}
            <a href="https://www.audiobookshelf.org" className="underline underline-offset-4">Audiobookshelf</a> connects
            with the login you made on it, and its ebooks, comics and audiobooks download to your phone when you open them.
            If its address only works on your home Wi-Fi, download books before you go out. Dropbox gets one folder
            for books, under Apps: put your ebooks, comics and audiobooks there, and the app can&rsquo;t see anything else in
            your Dropbox. Google Drive, OneDrive, a USB
            drive or another computer work through the Files app: choose A folder in Files. Your sign-in stays on your
            phone, and neither we nor your clubs see which books you have.
          </Faq>
          <Faq id="borrowing" q="Can my club borrow my ebooks and audiobooks?">
            Yes, in the iPhone app from version 1.4. Open your club&rsquo;s library, tap Add and choose Share one of your
            books. The app puts a copy in your own iCloud for your club to read from, which takes as much room there as the
            book. Each member who shares a book adds a copy for the club, and one copy is one open book. Nothing is kept on
            a clubmate&rsquo;s phone when they close it, and when you open it yourself, theirs closes. Clubmates can ask to
            take it offline for 1, 3 or 7 days, and you say yes or no each time. Everyone needs to be signed in to iCloud on
            their iPhone. Only share books you&rsquo;re allowed to lend. You can stop any time, in Settings under Books you
            share. It also ends when you leave the club or take the book out of your library. The app then deletes the copy
            from your iCloud.
          </Faq>
          <Faq q="How do I free up space on my phone without losing a book?">
            Hold a book from your iCloud, your home server or Dropbox in your files and choose Remove download. It stays in your
            library and comes back the next time you open it. Remove from all devices deletes a book in your iCloud
            everywhere; the files on your server and in Dropbox are never touched.
          </Faq>
          <Faq id="delete-account" q="How do I delete my account?">
            Settings → Account → Delete account, in the iPhone app, in the Android app or on the website. It removes your
            profile, library and progress straight away. Without the app, sign in here on the website and choose{" "}
            <Link href="/settings#account" className="underline underline-offset-4">Delete account in Settings</Link>, or
            email us from the address you sign in with and we&rsquo;ll delete it for you. What goes and what stays is in{" "}
            <Link href="/privacy" className="underline underline-offset-4">Privacy</Link>.
          </Faq>
        </dl>
      </Section>

      <Section title="How Book Worms is paid for" id="paid-for">
        <p>
          Book Worms is free, with no ads, and we never sell your data. Some links in a book&rsquo;s &ldquo;Get a
          copy&rdquo; card may earn us a small commission from the store when you buy or sign up through them.{" "}
          {AMAZON_DISCLOSURE} You pay the same price, the links carry nothing that identifies you, and commissions
          never decide which store is listed first: free and DRM-free copies always come before the rest.
        </p>
      </Section>

      <Section title="Book data">
        <p>Book Worms doesn&rsquo;t have its own catalog. Thank you to:</p>
        <ul className="mt-2 list-disc space-y-1 pl-5">
          {DATA_CREDITS.map((c) => (
            <li key={c.name}>
              <a href={c.url} className="underline underline-offset-4" rel="noreferrer" target="_blank">
                {c.name}
              </a>{" "}
              for {c.what}
            </li>
          ))}
        </ul>
        <p className="mt-2">
          Covers and descriptions belong to their publishers and authors. Rights holders can ask for anything to be
          removed: see <Link href="/terms" className="underline underline-offset-4">Copyright in the Terms of Use</Link>.
        </p>
      </Section>

      <Section title="More">
        <Link href="/terms" className="underline underline-offset-4">Terms of Use</Link> ·{" "}
        <Link href="/privacy" className="underline underline-offset-4">Privacy</Link>
      </Section>
    </LegalPage>
  );
}

function Faq({ q, id, children }: { q: string; id?: string; children: React.ReactNode }) {
  return (
    <div id={id} className="scroll-mt-24">
      <dt className="font-medium text-ink">{q}</dt>
      <dd>{children}</dd>
    </div>
  );
}

import type { Metadata } from "next";
import { LegalPage, LegalSection as Section } from "@/components/legal";
import { buttonClasses } from "@/components/ui/button";
import { APP_STORE_URL } from "@/domain/site";

export const metadata: Metadata = {
  title: "Book Worms at home",
  description: "Keep your books on your own computer, open them on your iPhone, and let your book club borrow the ones you share.",
};

const link = "underline underline-offset-4";

/**
 * The program for a member's own computer, and how to set it up. Anyone can read it signed out: the
 * iPhone app sends people here from Settings, Where your books live, Add your computer
 * (AddComputerSheet). home-server/README.md says the same, for whoever unpacks it.
 */
export default function AtHomePage() {
  return (
    <LegalPage title="Book Worms at home">
      <p className="leading-relaxed text-ink-muted">
        A small program for your own computer. It keeps your books there, with a copy of the ones in your iCloud, and
        opens them on your iPhone and iPad. Your clubs can read the ones you share straight from it, as many at a time as
        you have copies. They go from your computer to a phone, and never to Book Worms.
      </p>

      <Section title="What you need">
        <ul className="list-disc space-y-1.5 pl-5">
          <li>A Mac, Windows or Linux computer that can stay on. A clubmate can only read from it while it is on and awake.</li>
          <li>
            The{" "}
            <a href={APP_STORE_URL} className={link}>
              Book Worms iPhone app
            </a>
            , version 1.4 or newer.
          </li>
          <li>Books in files you own: EPUB, comics (CBZ and CBR) or audiobooks (M4B, M4A and MP3).</li>
        </ul>
      </Section>

      <Section title="Set it up">
        <ol className="list-decimal space-y-3 pl-5">
          <li>
            On the computer, install{" "}
            <a href="https://nodejs.org/en/download" className={link}>
              Node.js
            </a>
            , the free program it runs on.
          </li>
          <li>
            Download Book Worms at home and unpack it somewhere it can stay.
            <div className="mt-3">
              <a href="/at-home/book-worms-at-home.zip" download className={buttonClasses({})}>
                Download for Mac, Windows and Linux
              </a>
            </div>
          </li>
          <li>
            Open the folder and double-click <strong className="text-ink">Start on a Mac</strong> or{" "}
            <strong className="text-ink">Start on Windows</strong>. A page opens in your browser. If your Mac won&rsquo;t open
            the file, go to System Settings, Privacy &amp; Security, and choose Open Anyway. If Windows stops it, choose
            More info, then Run anyway, and allow private networks when it asks.
          </li>
          <li>
            On your iPhone, go to Settings, Where your books live, and Add your computer. Type the code it shows on
            that page, and say which folders your books are in.
          </li>
          <li>Choose who can reach it. The next part says how to let your club in.</li>
        </ol>
      </Section>

      <Section title="Let your club in">
        <p>
          Phones on your home Wi-Fi find the computer by themselves. Clubmates somewhere else need a way in. The quick one
          is free: download{" "}
          <a href="https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/" className={link}>
            cloudflared
          </a>
          , put it in the same folder, and pick My club, from anywhere. Cloudflare doesn&rsquo;t promise that these addresses
          stay up, so if you have a web address of your own, that is steadier. The README in the folder says how, and how to
          run it on a home server with Docker.
        </p>
      </Section>

      <Section title="Share a book">
        <ol className="list-decimal space-y-1.5 pl-5">
          <li>In the iPhone app, open your club, then Club library.</li>
          <li>Tap the plus, then Share one of your books.</li>
          <li>Pick the book and say how many copies you own.</li>
        </ol>
        <p className="mt-2">
          One copy is one open book. A clubmate opens yours whenever a copy is free, and nothing is saved on their phone. You
          always come first: when you open it yourself, theirs closes within seconds. You can stop sharing a book at any time.
        </p>
        <p className="mt-2">
          Somebody going on a trip can ask to take one offline for 1, 3 or 7 days. You say yes or no each time. That copy is
          theirs until the days are over, so if it&rsquo;s your only one, you can&rsquo;t open the book meanwhile. The app locks
          it when time is up, even with no connection.
        </p>
      </Section>

      <Section title="What you may share">
        Only share books you&rsquo;re allowed to lend. Many ebooks and audiobooks come with terms that say you may not, and the
        law differs from country to country. You decide what to share, and you&rsquo;re responsible for it.
      </Section>

      <Section title="Who can get in">
        A phone needs a ticket from Book Worms, which lasts an hour at most and opens the one book its reader has open, or
        your own books on your own phone. Without one the program answers nothing. Book Worms keeps your computer&rsquo;s name and address and which books
        you share, so it can send clubmates there. It never gets the files, or a list of the books you don&rsquo;t share.
      </Section>
    </LegalPage>
  );
}

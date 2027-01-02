import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage, LegalSection as Section, MailLink } from "@/components/legal";
import { OPERATOR_NAME, SUPPORT_EMAIL } from "@/domain/site";

export const metadata: Metadata = { title: "Privacy" };

const updated = "January 2, 2027";

/** Plain-language privacy policy, linked from the landing page, the App Store and Google/Apple sign-in setup. */
export default function PrivacyPage() {
  return (
    <LegalPage title="Privacy" updated={updated}>
      <Section title="The short version">
        Book Worms is a small app for book clubs and reading friends. We keep what the app needs to work, we
        don&rsquo;t sell it, we don&rsquo;t show ads, we don&rsquo;t track you across other apps or websites, and you
        can delete your account at any time.
      </Section>

      <Section title="Who runs Book Worms">
        Book Worms is made and run by {OPERATOR_NAME}, an independent developer, who decides how your data is
        used and is responsible for it (the &ldquo;data controller&rdquo;, in European terms). Contact:{" "}
        <MailLink email={SUPPORT_EMAIL} />.
      </Section>

      <Section title="What we keep">
        <ul className="list-disc space-y-1 pl-5">
          <li>Your email address, and your password if you set one (stored only as a secure hash).</li>
          <li>Your profile: display name, username, bio and picture.</li>
          <li>
            Your reading: books in your library, progress, reading sessions, goals, ratings and reviews, and any
            cover photo you upload for a book.
          </li>
          <li>
            How long you read or listened: while a book is open in the iPhone app, how much of it you covered, in how much
            time, and the speed the audiobook played at. When you log from an Audible screenshot, the listening speed it
            shows. Your pages an hour come from this, and only you can see them. How many days a book took you shows to
            friends and clubs who have the same book, unless you hide your reading dates or keep that book private.
          </li>
          <li>
            Quotes you save from a book, with your note and where the passage is. Each quote is a short passage you
            chose, never the book itself.
          </li>
          <li>
            Highlights, notes, bookmarks and saved words you make in the iPhone reader, so they follow you to another
            device and show on the book&rsquo;s page. Each holds a place in the book and, for a highlight or a saved
            word, the short passage you marked, never the book itself. Only you can see them. You can turn this off
            in the app&rsquo;s Settings; the ones you make after that stay on that iPhone.
          </li>
          <li>
            The page you&rsquo;re on in each ebook and comic you read in the iPhone app, so another device opens at the
            same one. It is a position and a percent, with no text from the book. Only you can see it, and the same
            switch turns it off.
          </li>
          <li>
            Your page: your status line, the look you pick for it, your Top 8 and theme book, and guestbook notes
            (the ones friends leave on your page and the ones you leave on theirs).
          </li>
          <li>
            Replies to reviews: the ones you write under a friend&rsquo;s review and the ones friends write under
            yours.
          </li>
          <li>
            Shelves you share: who you let see each one, the note you write on a book, the replies under it, the
            books friends suggest for it, and which shelf a copy was made from.
          </li>
          <li>
            Club activity: clubs you join, comments, reactions, votes, polls and meetings. When you comment on or
            react to a passage of a book, the short passage you picked and where it is, never the book itself.
          </li>
          <li>
            What you tell Discover: genres you like or avoid, the length you prefer, and the picks you turn down,
            with your reason if you give one.
          </li>
          <li>
            Messages you write in a club&rsquo;s chat or to a friend, your reactions, the book and place a message is
            about, which chats you muted and when you last opened each one.
          </li>
          <li>
            If you share a book with a club: which book, with which clubs, and the address of the copy Apple keeps in your
            iCloud. While somebody has one open, or saved to read offline: who, since when, until when, and a random code
            for their phone. When somebody asks to take one offline, that and your answer.
          </li>
          <li>Friends and cheers, plus anyone you block or report.</li>
          <li>Your settings, including your time zone (so meeting times read correctly).</li>
          <li>When you were last active in the app or on the website (one time, kept up to date), and the book you&rsquo;re reading right now.</li>
          <li>
            If you turn on notifications on your phone, the code Apple or Google names that copy of the app by, which lets
            us send them there. It goes when you sign out.
          </li>
          <li>
            Feedback you send from Settings, with the screen you were on, the app version and the kind of device or
            browser, so we can find the problem. If you test early versions through TestFlight, the comment,
            screenshot and device model you send from TestFlight reach the same list.
          </li>
        </ul>
      </Section>

      <Section title="What we don't keep">
        Book files stay yours. Ebooks and comics you open in the iPhone app stay on your device and, if you turn that
        on, in your own iCloud. Apple keeps them there for you, with a small note of which book in your library each
        file is. If you connect a home server, Dropbox or a folder in the app, your phone talks to it directly: its address,
        your sign-in and the list of books on it stay on your phone and never reach us. We can&rsquo;t see your iCloud,
        and book files are never sent to us. When you share a book with a club, the app puts a copy of it in your own
        iCloud, and a clubmate&rsquo;s phone reads it from there while the book is open. Apple stores it, and it counts toward
        your iCloud space. We keep only its address, which we give to a clubmate when they open the book. When you stop
        sharing it, the app deletes that copy the next time it is open. Story
        recaps and questions about a book run on your iPhone with Apple Intelligence; the book&rsquo;s text is not
        sent to us or to anyone else. Screenshots you use to log audiobook progress are read on your device and are
        not uploaded; only your place and the listening speed they show are saved. (On the website, the tool that reads them is downloaded once from a public code host; your
        screenshot is not sent to it.)
        <p className="mt-2">
          When you read along with an audiobook in the iPhone app, you can let Book Worms listen to it. iOS does this by
          sharing your screen with the app, asks you each time, and shows that sharing is on. It goes on after you close
          the book, so your place keeps up, and ends when you stop it or open another book. From version 1.4 on, it also ends by
          itself while you are away from the book&rsquo;s page: after 10 minutes with no audiobook playing, or after 30 minutes of
          other talk that is not in your book. While it is on, the app receives everything on the screen and all the sound your phone plays from other apps, not only the
          audiobook. The pictures are thrown away without being looked at. The sound is turned into words on your device
          with Apple&rsquo;s speech recognition, only to find your place in your own copy of the book. The pictures, the
          sound and the words are never saved, and never sent to us or anyone else. Your device keeps the pace it worked
          out for each book. Your reading log keeps that the page was following your audiobook, how much of the book you heard
          and for how long, so your reader portrait and your listening speed can count it. You can read along without listening, too.
        </p>
      </Section>

      <Section title="Sign in with Apple or Google">
        If you use Apple or Google to sign in, we receive your name and email address from them (Apple may give us
        a private relay address instead). We use it only to sign you in and fill in your profile.
      </Section>

      <Section title="Who can see what">
        Friends and members of your clubs can see your profile, what you&rsquo;re reading and your progress; you can
        narrow that in <Link href="/settings#privacy" className="underline underline-offset-4">Settings → Privacy</Link>.
        With &ldquo;Show when I&rsquo;m reading&rdquo; on, they also see when you&rsquo;re reading and when you were last
        active. Quotes you save are shown to the same people unless you mark a quote &ldquo;Only me&rdquo;. Notes in a
        guestbook can be read by the person whose page it is and by the people who can see their library. Replies under
        a review can be read by the people who can see that review. A shelf you made is seen by the people who can
        see your library, unless you set it to &ldquo;Only me&rdquo;. If you set a shelf to &ldquo;Anyone with the
        link&rdquo;, anyone who has its address can see its name, your name and photo, the books on it and the notes
        you wrote there, without an account; never your ratings, dates, cheers or replies, and never a book you keep
        private. Discussion and
        quotes are hidden from members who haven&rsquo;t reached that point in the book. People you block
        can&rsquo;t see you. If someone reports something you posted, the people who run Book Worms can see it in
        order to review the report.
        <p className="mt-2">
          Books you share with a club are shown to the club you share them with, under your name. The
          club sees who has one of the copies open right now, or offline and until when, and that includes you with your own.
          Closing the book removes that. Only you see who asks to take one offline. To open a
          book in someone&rsquo;s iCloud, Apple links your Apple Account to that book. We don&rsquo;t ask Apple for your name or
          email and don&rsquo;t show them to anyone.
        </p>
        <p className="mt-2">
          Messages to a friend can be read by the two of you, and a club&rsquo;s chat by the club&rsquo;s members, including
          people who join later. We store them so you can read them on any device and look back at them, and they
          aren&rsquo;t end-to-end encrypted. We don&rsquo;t read them unless someone reports one.
        </p>
        <p className="mt-2">
          You can delete your own messages at any time while you&rsquo;re in the chat: hold one, or open its menu on the
          website, and choose Delete. Its words are then gone for everyone, apart from our backups, which are kept for
          about 30 days, and a report, if somebody reported it. A report keeps a copy of that message and up to five
          before it, for the people who run Book Worms; a report from a club chat also shows the reported message to that
          club&rsquo;s owner and admins. We delete that copy 90 days after the report is settled. Messages are never sent by
          email, and they&rsquo;re not used for ads, usage stats or training AI.
        </p>
        <p className="mt-2">
          Your page needs an account to open unless you switch on &ldquo;Let anyone open my page&rdquo;, which is off
          until you do. With it on, anyone with your page&rsquo;s link sees your name, username, picture, bookplate, the
          year you joined, how many books you&rsquo;ve read, the kind of reader you are, your Top 8, what you&rsquo;re
          reading with your progress, and your latest books with your ratings. They never see private books, reviews,
          quotes, reading dates, friends or clubs. We ask search engines not to list these pages, and switching it off
          closes yours again.
        </p>
        <p className="mt-2">
          If you ask friends to help you pick your next book, anyone with that vote&rsquo;s link sees your name, the
          books you put up and, once they&rsquo;ve voted, the count. You see how many votes each book gets, not who
          voted for what. Someone voting without an account gets a random id in a cookie, so they have one vote and can
          change it; we keep a scrambled copy of that id with the vote, and both votes and ids go when you delete the vote.
        </p>
        <p className="mt-2">
          Profile photos and cover photos you upload are kept at unlisted web addresses. The app shows them only to
          the people above, but anyone who has a picture&rsquo;s exact address can open it.
        </p>
      </Section>

      <Section title="Notifications and email">
        We email you sign-in codes, and, if you leave them on, notifications about replies, meetings and friend
        requests. Push notifications go through Apple to an iPhone and through Google (Firebase Cloud Messaging) to an
        Android phone, and one about a message can show its first words, unless it&rsquo;s about a book you may not have
        finished. On Android the app tells Google nothing until you turn them on. Google then learns that the app is on
        your phone, its version, and the phone&rsquo;s model and system version, and each notification carries a scrambled
        code that says which account on the phone it is for. It never carries your email, and a name or username only
        where the notification&rsquo;s words, or the link to what it is about, have one. You choose which ones you get in{" "}
        <Link href="/settings#notifications" className="underline underline-offset-4">Settings → Notifications</Link>.
      </Section>

      <Section title="Usage stats">
        To learn which parts of the app are hard to use, the app counts events such as &ldquo;a screen was
        opened&rdquo;, &ldquo;progress was logged&rdquo; or &ldquo;a club was joined&rdquo;, with the platform, the
        app version and a few facts about the device: its screen layout (phone, tablet, folded or unfolded), light
        or dark theme, how new the account is (as &ldquo;first week&rdquo;, never the date) and, in the iPhone and
        Android apps, the phone&rsquo;s model, system version and text size. Each event carries a one-way scrambled code that stands in
        for your account, and a random code for that visit (held in memory, never saved on your device), so we
        can tell how many people did something but not who. Never your name, email, books, clubs or anything you
        type. The website saves nothing in your browser for these counts; the apps keep a list of the
        screens they have counted today, so each one counts once a day. The counts go to TelemetryDeck, which
        scrambles the code a second time and says it never stores IP addresses. They are not used for ads or
        shared with anyone else. Usage stats are on unless you switch them off in{" "}
        <Link href="/settings#feedback" className="underline underline-offset-4">Settings → Help improve Book Worms</Link>
        , on the website or in the app: one switch covers them all. While they are off, the website keeps
        one cookie that says so.
      </Section>

      <Section title="Crash and error reports">
        When the app crashes, stops answering or a page breaks, a short report goes to Sentry, the service that collects them, so we
        can find the fault and fix it. It says what kind of error it was, which part of our code was running, which
        screen was open, the screen layout, the app version, and the phone&rsquo;s model and system version (on the
        website, the browser and its version). Never your name, email, username, books, clubs or anything you type,
        and no code that stands in for your account: we can&rsquo;t tell whose report it is. Even the error&rsquo;s own
        message is left out unless it is one we know, because it could quote a title. We ask Sentry not to keep the
        IP address a report comes from, or to work out a place from it. The website saves nothing in your
        browser for this; the apps keep a report on your phone until it is sent. Sentry deletes reports after
        90 days at most. The switch for usage stats turns these off too, and until you sign in they are on. When something breaks on our server
        while it answers the app, that is reported in the same way: which part broke, not who asked.
      </Section>

      <Section title="Services we use">
        <ul className="list-disc space-y-1 pl-5">
          <li>Supabase stores the database, profile photos and cover photos you upload, and handles sign-in.</li>
          <li>
            Vercel hosts the website and, like any web host, sees your IP address and browser type when you visit.
          </li>
          <li>Resend delivers our emails.</li>
          <li>Apple delivers push notifications to your iPhone, and Google to your Android phone.</li>
          <li>TelemetryDeck receives the usage counts described above.</li>
          <li>Sentry receives the crash and error reports described above, and keeps them in the United States.</li>
          <li>
            Anthropic (the maker of Claude) writes the weekly &ldquo;Picked for you&rdquo; list in Discover. To do
            that it receives the titles and authors on your shelves and where each one stands (reading, finished,
            not finished, want to read), your ratings and moods for them, the genres and length you set in Discover,
            and the picks you turned down with your reason. Books you keep private are left out. It isn&rsquo;t sent
            your name, email or anything else about you. You can switch the list off in{" "}
            <Link href="/settings#privacy" className="underline underline-offset-4">Settings → Privacy</Link>, on the
            website or in the app: then nothing is sent and your current list is removed.
          </li>
          <li>
            Open Library, Google Books, Hardcover, Metron and Audible receive the words you type when you search
            for a book, comic or audiobook, so they can send back matching titles, and Audnexus is asked for an
            audiobook&rsquo;s chapter times. The Grand Comics Database is asked about a comic&rsquo;s ISBN to find the
            issues it collects. Our server asks on your behalf, so they aren&rsquo;t told who you are.
          </li>
          <li>
            Apple&rsquo;s store search receives a book&rsquo;s title and author so we can link to it on Apple Books.
            Our server asks, so Apple isn&rsquo;t told who you are.
          </li>
          <li>
            Cover pictures load straight from where they are kept (Open Library, Google Books, Hardcover or our
            own storage), so those services see your device&rsquo;s IP address, as any website you visit does.
          </li>
          <li>
            If you import from Goodreads, StoryGraph, Hardcover or Audible, the export file you choose is read to add your
            books and is not stored. We never ask for your password or an API key for those sites. For an Audible file,
            a book&rsquo;s Audible ID may be looked up in Audible&rsquo;s public catalog to find its author; nothing about
            you goes with it.
          </li>
          <li>
            When you open a store from a book&rsquo;s &ldquo;Get a copy&rdquo; card, you leave Book Worms. Some of
            those links go through the store&rsquo;s referral program (Bookshop.org, Kobo through Rakuten, Libro.fm
            through Awin, Apple, Amazon), which may set its own cookie to credit the sale. The store can see that
            you came from Book Worms, but the link says nothing about who you are, and we aren&rsquo;t told what you buy.
          </li>
        </ul>
        These services process data only to provide their part of the app.
      </Section>

      <Section title="Where your data is kept">
        Our database and website run in the United States. If you use Book Worms from another country, your data is
        sent to and kept in the United States.
      </Section>

      <Section title="Your data and your choices">
        <p>
          You can see and correct your details in Settings, and download what&rsquo;s in your account from{" "}
          <Link href="/settings#account" className="underline underline-offset-4">Settings → Account</Link>. You
          can also ask us by email to send you a copy, fix something or delete it, and we&rsquo;ll answer within 30
          days.
        </p>
        <p className="mt-2">
          We use your data to run the service you signed up for and to keep it safe (reports and blocks). Usage
          stats and crash reports rest on our interest in making the app easier to use and fixing what breaks, in a
          way that doesn&rsquo;t single you out; you can switch them off, and the weekly &ldquo;Picked for you&rdquo; list too. Depending on where you live (for example the EU or the UK), you may also have
          the right to object to or limit how your data is used, and to complain to your local data protection
          authority.
        </p>
      </Section>

      <Section title="How long we keep it">
        We keep your account data until you delete it or delete your account. Feedback and reports are kept after
        that, no longer linked to you, so we can keep fixing problems and keep people safe. Usage counts carry only
        the scrambled code, and crash reports not even that, so we can&rsquo;t pick yours out to remove them. Messages
        stay until their writer deletes them. What you delete can stay in our backups for about 30 days, and copies in
        our hosting services&rsquo; logs clear on their own schedule.
      </Section>

      <Section title="Deleting your account">
        Go to <Link href="/settings#account" className="underline underline-offset-4">Settings → Account</Link> and
        choose Delete account (in the iPhone and Android apps: You → the gear → Settings → Delete account). Your profile, library,
        progress, quotes, photos, guestbook notes, replies to reviews and shelves, and book suggestions are removed, and comments you left in clubs stay for the other
        members but are no longer linked to you. So do messages in a club&rsquo;s chat; your private conversations with
        friends are deleted for both of you. You can also ask us to do it by email.
      </Section>

      <Section title="Children">
        Book Worms is not meant for children under 13, or under the age at which you can agree to this on your own
        where you live (up to 16 in parts of Europe). If we learn that a younger child has an account, we delete it.
      </Section>

      <Section title="Changes">If this policy changes, we&rsquo;ll update the date at the top of this page.</Section>

      <Section title="Contact">
        Questions about your data: <MailLink email={SUPPORT_EMAIL} />.
      </Section>
    </LegalPage>
  );
}

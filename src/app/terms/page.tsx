import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage, LegalSection as Section, MailLink } from "@/components/legal";
import { OPERATOR_NAME, SUPPORT_EMAIL } from "@/domain/site";

export const metadata: Metadata = { title: "Terms of Use" };

const updated = "December 29, 2026";

/** Terms of Use and community rules. People agree to these when they sign in (web and iPhone). */
export default function TermsPage() {
  return (
    <LegalPage title="Terms of Use" updated={updated}>
      <Section title="The short version">
        Book Worms is a place to read with friends. Be kind, don&rsquo;t post anything abusive or illegal, and
        only share books you have the right to share. By creating an account or signing in you agree to these terms and to our{" "}
        <Link href="/privacy" className="underline underline-offset-4">Privacy Policy</Link>.
      </Section>

      <Section title="Your account">
        You need to be at least 13 to use Book Worms, or older if the law where you live sets a higher age for
        agreeing to an online service on your own. Keep your sign-in details to yourself; you&rsquo;re responsible
        for what happens in your account. You can delete it at any time in Settings.
      </Section>

      <Section title="Community rules">
        <p>There is no tolerance for objectionable content or abusive behavior. Don&rsquo;t post, in a profile, club,
        comment, review, reply, quote, shelf, guestbook note, meeting or anywhere else:</p>
        <ul className="mt-2 list-disc space-y-1 pl-5">
          <li>Harassment, threats or bullying.</li>
          <li>Hate speech, or attacks on people for who they are.</li>
          <li>Sexually explicit or violent material.</li>
          <li>Spam, scams or impersonation.</li>
          <li>Anything illegal, or that shares someone&rsquo;s private information.</li>
          <li>Pirated books, or links to them.</li>
        </ul>
        <p className="mt-2">Mark spoilers by posting at the right point in the book, so nobody reads ahead by accident.</p>
      </Section>

      <Section title="Reporting and blocking">
        You can report any person, club, comment, review, reply, shelf, quote, guestbook note or meeting, and block any person, from
        inside the app. We review
        every report within 24 hours. We remove content that breaks these rules and suspend or remove the accounts
        responsible. You can also turn on the profanity filter in Settings.
      </Section>

      <Section title="What you post">
        What you write is yours. By posting it you let us show it to the people you&rsquo;ve chosen to share it with
        (your friends and clubs) so the app can work. We may remove anything that breaks these terms. Only upload
        pictures you have the right to use, and keep saved quotes to short passages. If you send us feedback or
        ideas, we may use them to improve Book Worms without owing you anything.
      </Section>

      <Section title="Books and files">
        Book files you open in the app stay on your device and in the places you connect: your own iCloud, your home
        server, your Dropbox or a folder you choose. Book Worms never gets them. Only open files you have the right to use. Book details and covers come from public catalogs and belong to their
        owners.
        <p className="mt-2">
          You can choose to share a book with a club. The app then keeps a copy in your own iCloud, and the club&rsquo;s members can read it from there. You decide what to share, and you&rsquo;re responsible for it: share only books you have
          the right to lend, and no more copies at once than you own. If you borrow a book, use the app to read it, and don&rsquo;t copy it or pass it on. We can turn sharing off for a book, a club or everyone at any time, and
          we close the accounts of people who repeatedly share what they have no right to.
        </p>
      </Section>

      <Section title="Copyright">
        Covers, titles and other book details are shown only to identify books, and they remain the property of
        their publishers, authors and artists. If you own the rights to something shown in Book Worms, or to a book a
        member shares with a club, and want it removed, email <MailLink email={SUPPORT_EMAIL} /> with what it is, where it appears and how to reach you.
        We take it down promptly, and we close the accounts of people who repeatedly post material that
        isn&rsquo;t theirs.
      </Section>

      <Section title="Suggestions and recaps">
        The weekly &ldquo;Picked for you&rdquo; list is written by an AI model (Claude, made by Anthropic), and
        story recaps in the iPhone reader are written on your phone by Apple Intelligence. They can be wrong or
        miss the mark, so treat them as suggestions. You can switch the weekly list off in Settings → Privacy.
      </Section>

      <Section title="Stores we link to">
        A book&rsquo;s &ldquo;Get a copy&rdquo; card links to stores and libraries run by other people. What you
        buy or borrow there is between you and them. Some of those links may earn us a commission:{" "}
        <Link href="/support#paid-for" className="underline underline-offset-4">how Book Worms is paid for</Link>.
      </Section>

      <Section title="The service">
        Book Worms is provided as is, without warranties. We work to keep it running and your data safe, but we
        can&rsquo;t promise it will always be available or free of mistakes, and to the extent the law allows we
        aren&rsquo;t liable for losses from using it. We may change or end the service, and we&rsquo;ll update these
        terms when they change. If you got the app from the App Store, Apple&rsquo;s standard license agreement also
        applies, and Apple isn&rsquo;t responsible for the app or its content.
      </Section>

      <Section title="Contact">
        Book Worms is run by {OPERATOR_NAME}. Questions, or something we should look at:{" "}
        <MailLink email={SUPPORT_EMAIL} />.
      </Section>
    </LegalPage>
  );
}

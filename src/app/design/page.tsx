import type { Metadata } from "next";
import { Wordmark } from "@/components/brand";
import { ThemeToggle } from "@/components/theme-toggle";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { ProgressBar } from "@/components/ui/progress";
import { ClubOnBook } from "@/components/continue-reading-club";
import { Leaderboard, RaceLine, type RacePerson } from "@/components/race-line";
import { PresenceAvatar } from "@/components/reading-now";
import { AddQuote, QuoteItem, type QuoteBook } from "@/components/quotes";
import { COVERED_ON_BOOK, lockedQuotesMessage, type Quote } from "@/domain/quotes";
import { lockedMessage } from "@/domain/spoilers";

export const metadata: Metadata = { title: "Design system" };

const swatches = [
  ["bg", "bg-bg"], ["surface", "bg-surface"], ["primary", "bg-primary"], ["surface-sunken", "bg-surface-sunken"], ["line", "bg-line"],
  ["ink", "bg-ink"], ["ink-muted", "bg-ink-muted"], ["accent", "bg-accent"], ["accent-soft", "bg-accent-soft"],
  ["success", "bg-success"], ["warning", "bg-warning"], ["danger", "bg-danger"], ["aurora", "bg-aurora"],
] as const;

const SAMPLE_PEOPLE = new Map<string, RacePerson>(
  [
    ["me", "You Reader"],
    ["sam", "Sam Reader"],
    ["kit", "Kit Listener"],
    ["olive", "Olive Owner"],
    ["lee", "Lee Paper"],
  ].map(([id, name]) => [id, { id, username: id, display_name: name, avatar_url: null }]),
);
const SAMPLE_RACE = [
  { user_id: "me", percent: 44, week_ago_percent: 30, finished: false },
  { user_id: "sam", percent: 58, week_ago_percent: 35, finished: false },
  { user_id: "kit", percent: 61, week_ago_percent: 50, finished: false },
  { user_id: "olive", percent: 100, week_ago_percent: 80, finished: true },
  { user_id: "lee", percent: 12, week_ago_percent: 0, finished: false },
];
// Two have finished, two are neck and neck: photos stand side by side, never on top of each other.
const SAMPLE_CLOSE_RACE = [
  { user_id: "me", percent: 100, week_ago_percent: 90, finished: true },
  { user_id: "olive", percent: 100, week_ago_percent: 80, finished: true },
  { user_id: "sam", percent: 51, week_ago_percent: 35, finished: false },
  { user_id: "kit", percent: 50, week_ago_percent: 50, finished: false },
];
// A big club: ten have finished, and people who haven't got far share the start of the line.
const SAMPLE_BIG_RACE = [
  ...SAMPLE_CLOSE_RACE,
  ...Array.from({ length: 8 }, (_, i) => ({ user_id: `finisher-${i}`, percent: 100, week_ago_percent: 90, finished: true })),
  ...Array.from({ length: 3 }, (_, i) => ({ user_id: `starter-${i}`, percent: i, week_ago_percent: 0, finished: false })),
];
const SAMPLE_BOARD = [
  { user_id: "kit", days_this_week: 6, streak: 12, books_this_year: 31 },
  { user_id: "me", days_this_week: 5, streak: 5, books_this_year: 18 },
  { user_id: "sam", days_this_week: 3, streak: 0, books_this_year: 22 },
];

const SAMPLE_QUOTE_BOOK: QuoteBook = {
  id: "00000000-0000-4000-8000-000000000001",
  title: "Piranesi",
  authors: ["Susanna Clarke"],
  chapters: [
    { index: 0, title: "Part 1: Piranesi", startPercent: 0, endPercent: 24, audioStart: null, audioEnd: null },
    { index: 1, title: "Part 2: The Other", startPercent: 24, endPercent: 51, audioStart: null, audioEnd: null },
    { index: 2, title: "Part 3: The Prophet", startPercent: 51, endPercent: 100, audioStart: null, audioEnd: null },
  ],
  totalPages: 272,
  startPercent: 34,
};
const sampleQuote = (over: Partial<Quote>): Quote => ({
  id: "00000000-0000-4000-8000-00000000000a",
  user_id: "me",
  book_id: SAMPLE_QUOTE_BOOK.id,
  body: "The Beauty of the House is immeasurable; its Kindness infinite.",
  note: null,
  percent: 2,
  place_label: "Part 1: Piranesi",
  visibility: "shelf",
  pinned: false,
  source: "manual",
  created_at: "2026-12-13T00:00:00Z",
  mine: true,
  covered: false,
  ...over,
});
const SAMPLE_SOURCE = { title: "Piranesi", authors: ["Susanna Clarke"] };

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="flex flex-col gap-4 border-t border-line py-10">
      <h2 className="text-xs font-semibold tracking-[0.12em] text-ink-faint uppercase">{title}</h2>
      {children}
    </section>
  );
}

/** Living style guide. Use the toggle to compare Night and Paper. */
export default function DesignPage() {
  return (
    <main id="main" tabIndex={-1} className="mx-auto max-w-4xl px-6 py-10">
      <div className="flex items-center justify-between gap-4">
        <Wordmark />
        <ThemeToggle />
      </div>
      <h1 className="mt-8 font-display text-4xl font-semibold tracking-tight">Aurora design system</h1>
      <p className="mt-2 max-w-prose text-ink-muted">
        Sleek Night by default, warm Paper when you want light: glass panels over a soft glow, cream pill buttons. Fraunces for reading moments, Inter for everything you tap. The aurora
        gradient is reserved for progress and the brand.
      </p>

      <Section title="Color">
        <div className="grid grid-cols-3 gap-3 sm:grid-cols-6">
          {swatches.map(([name, cls]) => (
            <div key={name} className="flex flex-col gap-1.5">
              <div className={`${cls} h-14 rounded-md border border-line`} />
              <span className="text-xs text-ink-muted">{name}</span>
            </div>
          ))}
        </div>
      </Section>

      <Section title="Type">
        <p className="font-display text-5xl font-semibold tracking-tight">The House is valuable</p>
        <p className="font-display text-2xl">Its beauty is immeasurable; its kindness infinite.</p>
        <p className="max-w-prose text-[15px] leading-relaxed text-ink-muted">
          Body text is Inter at 15px with relaxed leading. Long-form reading in the phase 2 reader will use the display serif.
        </p>
      </Section>

      <Section title="Buttons">
        <div className="flex flex-wrap items-center gap-3">
          <Button>Primary</Button>
          <Button variant="secondary">Secondary</Button>
          <Button variant="ghost">Ghost</Button>
          <Button variant="danger">Leave club</Button>
          <Button size="sm">Small</Button>
          <Button size="lg">Large</Button>
          <Button disabled>Disabled</Button>
        </div>
      </Section>

      <Section title="Inputs and feedback">
        <div className="grid max-w-md gap-3">
          <Input placeholder="Search books" aria-label="Search books" />
          <Alert>Your progress is saved.</Alert>
          <Alert tone="success">You joined Tuesday Readers.</Alert>
          <Alert tone="danger">That code didn&rsquo;t work.</Alert>
        </div>
      </Section>

      <Section title="Reading">
        <Card className="max-w-md">
          <CardHeader>
            <CardTitle>Piranesi</CardTitle>
            <Badge tone="accent">Reading now</Badge>
          </CardHeader>
          <CardBody className="flex gap-4">
            <BookCover title="Piranesi" authors={["Susanna Clarke"]} />
            <div className="flex flex-1 flex-col gap-3">
              <div className="flex items-center gap-2">
                <Avatar name="Olive Owner" size="sm" />
                <Avatar name="Sam Reader" size="sm" />
                <Avatar name="Kit Listener" size="sm" />
              </div>
              <ProgressBar value={61} label="Your progress" />
              <span className="text-sm text-ink-muted">61% · page 166 of 272</span>
              <p className="text-xs text-ink-faint">{lockedMessage(3, 72)}</p>
            </div>
          </CardBody>
        </Card>
      </Section>

      <Section title="Club race">
        <Card className="max-w-xl">
          <CardHeader>
            <CardTitle>Where everyone is</CardTitle>
            <span className="flex items-center gap-2 text-xs text-ink-faint">
              <PresenceAvatar name="Kit Listener" size="sm" reading /> reading now
            </span>
          </CardHeader>
          <CardBody className="flex flex-col gap-6">
            <RaceLine rows={SAMPLE_RACE} people={SAMPLE_PEOPLE} viewerId="me" readingIds={new Set(["kit"])} />
            <RaceLine rows={SAMPLE_CLOSE_RACE} people={SAMPLE_PEOPLE} viewerId="me" readingIds={new Set()} filled />
            <RaceLine rows={SAMPLE_BIG_RACE} people={SAMPLE_PEOPLE} viewerId="me" readingIds={new Set()} filled />
            {/* On Home's Continue reading card. */}
            <ClubOnBook clubId="sample" line="Your club meets Sun, Jan 10" race={SAMPLE_RACE} people={SAMPLE_PEOPLE} viewerId="me" />
            <Leaderboard rows={SAMPLE_BOARD} people={SAMPLE_PEOPLE} viewerId="me" />
          </CardBody>
        </Card>
      </Section>

      <Section title="Quotes">
        <Card className="flex max-w-xl flex-col gap-3 p-5">
          <h3 className="font-display text-lg font-semibold tracking-tight text-ink">Quotes</h3>
          <ul className="flex flex-col gap-5">
            <QuoteItem quote={sampleQuote({ pinned: true })} source={SAMPLE_SOURCE} coveredText="" filterProfanity book={SAMPLE_QUOTE_BOOK} />
            <QuoteItem
              quote={sampleQuote({ id: "00000000-0000-4000-8000-00000000000b", visibility: "private", percent: null, place_label: null, body: "Perhaps even people you like and admire immensely can make you see the World in ways you would rather not." })}
              source={SAMPLE_SOURCE}
              coveredText=""
              filterProfanity
              book={SAMPLE_QUOTE_BOOK}
            />
          </ul>
          <AddQuote book={SAMPLE_QUOTE_BOOK} />
          <div className="h-px bg-line" />
          <h3 className="text-xs font-medium tracking-wide text-ink-faint uppercase">From your friends and clubs</h3>
          <ul className="flex flex-col gap-5">
            <QuoteItem
              quote={sampleQuote({ id: "00000000-0000-4000-8000-00000000000c", mine: false, percent: 30, place_label: "p. 82", note: "This is the whole book in one line." })}
              byline={{ name: "Sam Reader", href: "/design", avatar: { name: "Sam Reader", src: null } }}
              source={SAMPLE_SOURCE}
              coveredText={COVERED_ON_BOOK}
              filterProfanity
            />
            <QuoteItem
              quote={sampleQuote({ id: "00000000-0000-4000-8000-00000000000d", mine: false, covered: true })}
              byline={{ name: "Kit Listener", href: "/design", avatar: { name: "Kit Listener", src: null } }}
              source={SAMPLE_SOURCE}
              coveredText={COVERED_ON_BOOK}
              filterProfanity
            />
          </ul>
          <p className="text-sm text-ink-muted">{lockedQuotesMessage(2, 61)}</p>
        </Card>
      </Section>

      <Section title="Empty states">
        <EmptyState title="No clubs yet" action={<Button size="sm">Start a club</Button>}>
          Start one for your friends, or open an invite link someone sent you.
        </EmptyState>
      </Section>
    </main>
  );
}

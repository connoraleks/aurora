import Link from "next/link";
import { MORE_ICON, MoreRow } from "@/app/(app)/books/[bookId]/more-list";
import { BookMenu } from "@/components/book-menu";
import { AskForItBack, LendForm, LoanButtons } from "@/components/lending";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { ProgressBar } from "@/components/ui/progress";
import {
  LENDING_COPY,
  REMIND_FIRST,
  borrowOffer,
  borrowedLine,
  canHaveMoreTime,
  dueLine,
  firstName,
  holderLine,
  lendRowValue,
  loanDay,
  requestLine,
  returnLine,
  type Borrowing,
  type FriendCopy,
  type LoanInboxItem,
} from "@/domain/lending";
import { getFriendsLending, getMyBorrowing, getMyLending } from "@/lib/lending";
import { dayKey } from "@/domain/stats";

const asked = (at: string, today: string, timeZone: string) => `Asked ${loanDay(dayKey(at, timeZone), today)}`;

/** The mark of the lending shelf: a book in an open hand. */
export function LendIcon({ className = "size-5" }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={className} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d={MORE_ICON.lend} />
    </svg>
  );
}

/** "Lend this copy" in a book's More: the switch and its choices, or who has it and who waits. */
export async function LendRow({
  bookId,
  copyId,
  isPrivate,
  libraryHidden,
  today,
  timeZone,
}: {
  bookId: string;
  copyId: string;
  isPrivate: boolean;
  /** Your library is set to Only me: nobody would see it. */
  libraryHidden: boolean;
  today: string;
  timeZone: string;
}) {
  const [mine, borrowed] = await Promise.all([getMyLending(), getMyBorrowing()]);
  const copy = mine.find((c) => c.user_book_id === copyId) ?? null;
  // The copy you have is a friend's: not yours to lend on.
  if (!copy && borrowed.some((b) => b.status === "lent" && b.my_book_id === bookId)) return null;
  const loan = copy?.loan ?? null;
  const waiting = copy?.waiting ?? [];
  return (
    <MoreRow id="lend" icon={MORE_ICON.lend} label="Lend this copy" value={lendRowValue(copy)}>
      {loan && (
        <div className="flex flex-col gap-3 rounded-xl border border-line bg-surface-sunken p-4">
          <div className="flex items-center gap-3">
            <Avatar name={loan.person?.display_name ?? "A friend"} src={loan.person?.avatar_url} />
            <div className="flex min-w-0 flex-1 flex-col gap-1.5">
              <p className="text-sm font-semibold text-ink">{holderLine(loan.person, loan.percent)}</p>
              {loan.percent != null && loan.percent > 0 && <ProgressBar value={loan.percent} label={holderLine(loan.person, loan.percent)} className="h-1.5" />}
            </div>
          </div>
          <p className="text-sm text-ink-muted">{loan.asked_back ? "You asked for it back." : `${dueLine(loan.due_on, today)}.`}</p>
          <div className="flex flex-wrap items-center gap-2">
            {!loan.asked_back && <AskForItBack loan={loan.id} bookId={bookId} name={firstName(loan.person, "your friend")} />}
            <LoanButtons inline loan={loan.id} bookId={bookId} buttons={[{ op: "return", label: "I have it back" }]} />
          </div>
        </div>
      )}
      {copy?.kept && !loan && (
        <div className="flex flex-col gap-3 rounded-xl border border-line bg-surface-sunken p-4">
          <p className="text-sm text-ink-muted">
            It&apos;s home, and yours for now.{waiting.length > 0 ? " Friends stay on the waitlist until you're done with it." : " Friends can't ask for it until you're done with it."}
          </p>
          <LoanButtons loan={copy.user_book_id} bookId={bookId} buttons={[{ op: "ready", label: "Ready to lend again", variant: "primary" }]} />
        </div>
      )}
      {waiting.length > 0 && (
        <div className="flex flex-col">
          <h3 className="text-xs font-semibold tracking-wide text-ink-muted uppercase">Waiting</h3>
          <ol className="flex flex-col divide-y divide-line">
            {waiting.map((w, i) => (
              <li key={w.id} className="flex flex-wrap items-center gap-x-3 gap-y-2 py-3">
                <span className="w-3 text-sm text-ink-faint tabular-nums">{i + 1}</span>
                <Avatar name={w.person?.display_name ?? "A friend"} src={w.person?.avatar_url} size="sm" />
                <span className="flex min-w-0 flex-1 basis-32 flex-col">
                  <span className="truncate text-sm font-medium text-ink">{w.person?.display_name ?? "A friend"}</span>
                  <span className="text-xs text-ink-muted">{w.message ? `“${w.message}”` : asked(w.asked_at, today, timeZone)}</span>
                </span>
                <LoanButtons
                  loan={w.id}
                  bookId={bookId}
                  label={w.person?.display_name}
                  buttons={[
                    // One at a time: nobody else gets it until it's back.
                    ...(loan ? [] : [{ op: "lend" as const, label: "Lend it", variant: i === 0 && !copy?.kept ? ("primary" as const) : ("secondary" as const) }]),
                    { op: "not_now" as const, label: "Not now", variant: "ghost" as const },
                  ]}
                />
              </li>
            ))}
          </ol>
        </div>
      )}
      {isPrivate ? (
        <p className="text-sm text-ink-muted">{LENDING_COPY.privateBook}</p>
      ) : (
        <>
          <LendForm copy={copyId} bookId={bookId} on={copy?.on ?? false} days={copy?.on ? copy.remind_days : REMIND_FIRST} note={copy?.note ?? ""} waiting={waiting.length} />
          {libraryHidden && <p className="text-sm text-ink-muted">{LENDING_COPY.hiddenLibrary}</p>}
        </>
      )}
      <p className="text-xs text-ink-faint">
        {LENDING_COPY.promise} {LENDING_COPY.paperOnly}
      </p>
    </MoreRow>
  );
}

/** Friends' copies you could borrow, first in Get a copy. Nothing while you have one of them. */
export function BorrowOffers({ copies, today }: { copies: FriendCopy[]; today: string }) {
  return (
    <ul className="flex flex-col divide-y divide-line">
      {copies.map((c) => {
        const offer = borrowOffer(c, today);
        return (
          <li key={c.user_book_id} className="flex items-center gap-3 py-3 first:pt-0">
            <Avatar name={c.owner.display_name} src={c.owner.avatar_url} />
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="text-sm font-semibold text-ink">{offer.title}</span>
              <span className="text-xs text-ink-muted">{offer.detail}</span>
            </span>
            <ButtonLink href={`/friends/lending/${c.user_book_id}`} size="sm" variant={offer.action === "Ask" ? "primary" : "secondary"} aria-label={`${offer.action}: ${offer.title}`}>
              {offer.action}
            </ButtonLink>
          </li>
        );
      })}
    </ul>
  );
}

/** What friends would lend you of this book, for Get a copy; empty once you have one of them. */
export async function getBorrowOffers(bookId: string): Promise<FriendCopy[]> {
  const copies = await getFriendsLending(bookId);
  return copies.some((c) => c.with_me) ? [] : copies;
}

function ReturnButtons({ loan, today, bookId, inline }: { loan: Borrowing; today: string; bookId: string; inline?: boolean }) {
  return (
    <LoanButtons
      inline={inline}
      loan={loan.id}
      bookId={bookId}
      label={loan.book.title}
      buttons={[
        { op: "return", label: "I gave it back", variant: "secondary" },
        ...(canHaveMoreTime(loan, today) ? [{ op: "more_time" as const, label: "Two more weeks", variant: "ghost" as const }] : []),
      ]}
    />
  );
}

/** Under where you are with a book you borrowed: whose it is, when it goes back, and giving it back. */
export async function BorrowedCard({ bookId, today }: { bookId: string; today: string }) {
  const loan = (await getMyBorrowing()).find((b) => b.status === "lent" && (b.my_book_id === bookId || b.book.id === bookId));
  if (!loan) return null;
  const line = borrowedLine(loan, today);
  return (
    <Card id="borrowed" className="flex scroll-mt-24 flex-col gap-3 p-card">
      <div className="flex items-start gap-3">
        <span className="mt-0.5 shrink-0 text-accent">
          <LendIcon />
        </span>
        <div className="flex min-w-0 flex-col gap-0.5">
          <p className="text-sm font-semibold text-ink">{line.title}</p>
          {line.detail && <p className="text-sm text-ink-muted">{line.detail}</p>}
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ReturnButtons inline loan={loan} today={today} bookId={bookId} />
        {loan.owner && (
          <ButtonLink href={`/messages/with/${loan.owner.username}`} prefetch={false} size="sm" variant="ghost" aria-label={`Message ${firstName(loan.owner)}`}>
            Message
          </ButtonLink>
        )}
      </div>
    </Card>
  );
}

/** Lending in Social's "For you": requests to answer, and books that should go back soon. */
export function LoanInboxList({ items, today }: { items: LoanInboxItem[]; today: string }) {
  if (items.length === 0) return null;
  return (
    <ul id="lending" className="flex scroll-mt-24 flex-col divide-y divide-line">
      {items.map((item) => {
        const book = item.kind === "request" ? item.copy.book : item.loan.book;
        const href = item.kind === "request" ? `/books/${book.id}#lend` : `/books/${item.loan.my_book_id ?? book.id}`;
        return (
          <li key={item.kind === "request" ? item.request.id : item.loan.id} className="flex items-start gap-3 py-3">
            <BookMenu bookId={item.kind === "return" ? (item.loan.my_book_id ?? book.id) : book.id} title={book.title} compact className="shrink-0">
              <Link href={href} className="block" tabIndex={-1} aria-hidden>
                <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-10" />
              </Link>
            </BookMenu>
            <div className="flex min-w-0 flex-1 flex-col gap-2">
              <Link href={href} className="flex flex-col hover:text-accent">
                <span className="line-clamp-2 text-sm font-semibold text-ink">{book.title}</span>
                <span className="text-xs text-ink-muted">{item.kind === "request" ? requestLine(item) : returnLine(item.loan, today)}</span>
                {item.kind === "request" && item.request.message && <span className="text-xs text-ink-muted">“{item.request.message}”</span>}
              </Link>
              {item.kind === "request" ? (
                <LoanButtons
                  loan={item.request.id}
                  bookId={book.id}
                  label={book.title}
                  buttons={[
                    { op: "lend", label: "Lend it", variant: "primary" },
                    { op: "not_now", label: "Not now", variant: "ghost" },
                  ]}
                />
              ) : (
                <ReturnButtons loan={item.loan} today={today} bookId={item.loan.my_book_id ?? book.id} />
              )}
            </div>
          </li>
        );
      })}
    </ul>
  );
}

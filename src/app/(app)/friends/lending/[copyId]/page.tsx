import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { BorrowForm, LoanButtons } from "@/components/lending";
import { Avatar } from "@/components/ui/avatar";
import { BackLink } from "@/components/ui/back-link";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { SectionCard } from "@/components/ui/section-card";
import { borrowOffer, firstName, lendingTime, loanDay, waitlistNow } from "@/domain/lending";
import { dayKey } from "@/domain/stats";
import { getFriendsLending } from "@/lib/lending";
import { getMyProfile } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Borrow a copy" };

/** One friend's copy: who has it, who waits, and asking for it. BorrowCopyView in the iPhone app. */
export default async function BorrowPage({ params }: PageProps<"/friends/lending/[copyId]">) {
  const { copyId } = await params;
  const [copies, me, timeZone] = await Promise.all([getFriendsLending(), getMyProfile(), getViewerTimeZone()]);
  const copy = copies.find((c) => c.user_book_id === copyId);
  if (!copy) notFound();
  const today = dayKey(new Date(), timeZone);
  const { book, owner } = copy;
  const name = firstName(owner);
  const offer = borrowOffer(copy, today);
  const now = waitlistNow(copy, today);
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-5">
      <CoverBackdrop book={book} />
      <BackLink href="/friends/lending" label="Friends' lending shelf" />
      <header className="flex items-center gap-4">
        <Link href={`/books/${book.id}`} className="shrink-0">
          <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-20" priority />
        </Link>
        <div className="flex min-w-0 flex-col gap-1">
          <p className="text-sm font-medium text-ink-muted">{offer.title}</p>
          <h1 className="font-display text-2xl leading-tight font-semibold tracking-tight text-balance text-ink sm:text-3xl">{book.title}</h1>
          <p className="text-sm text-ink-muted">{[book.authors[0], lendingTime(copy.remind_days)].filter(Boolean).join(" · ")}</p>
        </div>
      </header>

      {(now || copy.waiting.length > 0) && (
        <SectionCard title="Waitlist">
          <ol className="-my-3 flex flex-col divide-y divide-line">
            {now && (
              <li className="flex items-center gap-3 py-3">
                <span className="w-4" />
                <Avatar name={copy.with_me ? (me?.display_name ?? "You") : (now.person?.display_name ?? "A friend")} src={copy.with_me ? me?.avatar_url : now.person?.avatar_url} />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="text-sm font-semibold text-ink">{copy.with_me ? "You have it now" : now.title}</span>
                  <span className="text-xs text-ink-muted">{now.detail}</span>
                </span>
              </li>
            )}
            {copy.waiting.map((w, i) => {
              const who = w.me ? me : w.person;
              return (
                <li key={`${w.asked_at}-${i}`} className="flex items-center gap-3 py-3">
                  <span className="w-4 text-sm text-ink-faint tabular-nums">{i + 1}</span>
                  <Avatar name={who?.display_name ?? "A friend"} src={who?.avatar_url} />
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm font-semibold text-ink">{w.me ? "You" : (who?.display_name ?? `A friend of ${name}`)}</span>
                    <span className="text-xs text-ink-muted">Asked {loanDay(dayKey(w.asked_at, timeZone), today)}</span>
                  </span>
                </li>
              );
            })}
          </ol>
        </SectionCard>
      )}

      {copy.with_me ? (
        <div>
          <ButtonLink href={`/books/${book.id}`}>Open the book</ButtonLink>
        </div>
      ) : copy.my_request ? (
        <div className="flex flex-col gap-3">
          <p className="text-sm text-ink-muted">
            {offer.detail}. You get a notification when {name} says yes.
          </p>
          <LoanButtons loan={copy.my_request} bookId={book.id} buttons={[{ op: "cancel", label: copy.waiting.length > 1 || now ? "Leave the waitlist" : "Take back your request" }]} />
        </div>
      ) : copy.not_now ? (
        <p className="text-sm text-ink-muted">{name} said not right now. You can ask again in a couple of weeks.</p>
      ) : (
        <BorrowForm copy={copy.user_book_id} bookId={book.id} owner={name} waitlist={!!now || copy.waiting.length > 0} />
      )}
    </div>
  );
}

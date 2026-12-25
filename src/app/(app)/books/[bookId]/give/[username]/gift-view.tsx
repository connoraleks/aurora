import { CoverBackdrop } from "@/components/cover-backdrop";
import { StoreRow } from "@/components/store-row";
import { BackLink } from "@/components/ui/back-link";
import { BookCover } from "@/components/ui/book-cover";
import { SectionCard } from "@/components/ui/section-card";
import type { GiftPage } from "@/lib/give-a-book";

/** The book, who it's for, and the stores that can send it. The same as GiveBookSheet in the iPhone app. */
export function GiftView({ gift }: { gift: GiftPage }) {
  const { book, friend } = gift;
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-5">
      <CoverBackdrop book={book} />
      <BackLink href={`/people/${friend.username}#bookcase-title`} label={`${friend.first_name}'s bookcase`} />
      <header className="flex items-center gap-4">
        <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-16" />
        <div className="flex min-w-0 flex-col gap-1">
          <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">Give to {friend.first_name}</p>
          <h1 className="font-display text-2xl leading-tight font-semibold tracking-tight text-ink">{book.title}</h1>
          <p className="text-sm text-ink-muted">{[book.authors.join(", "), `${friend.first_name} wants to read this`].filter(Boolean).join(" · ")}</p>
        </div>
      </header>
      <SectionCard title="Pick how to give it">
        <ul className="divide-y divide-line">
          {gift.choices.map((choice) => (
            <li key={choice.id}>
              <StoreRow
                store={choice.id}
                monogram={choice.monogram}
                name={
                  <>
                    {choice.kind} <span className="font-normal text-ink-muted">· {choice.store}</span>
                  </>
                }
                detail={choice.detail}
                url={choice.url}
                referral={choice.referral}
              />
            </li>
          ))}
        </ul>
        <p className="border-t border-line pt-3 text-xs text-ink-faint">{gift.footnote}</p>
      </SectionCard>
    </div>
  );
}

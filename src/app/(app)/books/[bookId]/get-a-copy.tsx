import { StoreLink } from "@/components/usage-stats";
import { Badge } from "@/components/ui/badge";
import { buttonClasses } from "@/components/ui/button";
import type { CopyGroup, CopyLink, CopyNote, CopyTone, GetACopy } from "@/domain/get-a-copy";
import { STORE_NAMES, fromList } from "@/domain/usage-stats";
import { getBookCopies } from "@/lib/book-sources";
import { cn } from "@/lib/cn";
import { Section } from "./sections";

/** Green for a copy that will open here, amber for "check first", grey for a plain fact. */
const BADGE_TONE: Record<CopyTone, "success" | "warning" | "neutral"> = { good: "success", warn: "warning", plain: "neutral" };
const NOTE_TONE: Record<CopyTone, { box: string; dot: string }> = {
  good: { box: "bg-success-soft", dot: "bg-success" },
  warn: { box: "bg-warning-soft", dot: "bg-warning" },
  plain: { box: "bg-surface-sunken", dot: "bg-ink-faint" },
};

function Note({ note }: { note: CopyNote }) {
  return (
    <p className={cn("flex items-start gap-2 rounded-xl px-3 py-2.5 text-sm text-ink", NOTE_TONE[note.tone].box)}>
      <span aria-hidden className={cn("mt-1.5 size-2 shrink-0 rounded-full", NOTE_TONE[note.tone].dot)} />
      <span>
        {note.lead && <strong className="font-semibold">{note.lead} </strong>}
        {note.text}
      </span>
    </p>
  );
}

function StoreRow({ link }: { link: CopyLink }) {
  return (
    <li>
      <StoreLink
        store={fromList(STORE_NAMES, link.id, "other")}
        href={link.url}
        target="_blank"
        rel="noopener noreferrer"
        className="group flex items-center gap-3 py-2.5"
        aria-label={`${link.name}: ${link.detail}. ${link.tagLabel}. Opens in a new tab.`}
      >
        <span aria-hidden className="grid size-9 shrink-0 place-items-center rounded-xl border border-line bg-surface-sunken text-sm font-bold text-ink">
          {link.monogram}
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="text-[15px] font-semibold text-ink underline-offset-2 group-hover:underline">{link.name}</span>
          <span className="text-xs text-ink-muted">{link.detail}</span>
        </span>
        <Badge tone={BADGE_TONE[link.tagTone]} className="shrink-0 whitespace-nowrap">
          {link.tagLabel}
        </Badge>
        <svg aria-hidden viewBox="0 0 24 24" className="size-4 shrink-0 text-ink-faint" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M8 16 16 8M9 8h7v7" />
        </svg>
      </StoreLink>
    </li>
  );
}

function Group({ group }: { group: CopyGroup }) {
  return (
    <div className="flex flex-col gap-1">
      <h3 className="text-xs font-medium tracking-wide text-ink-faint uppercase">{group.title}</h3>
      {group.note && <Note note={group.note} />}
      <ul className="divide-y divide-line">
        {group.links.map((link) => (
          <StoreRow key={link.id} link={link} />
        ))}
      </ul>
    </div>
  );
}

/**
 * "Get a copy": a free public-domain ebook when there is one, then stores that sell ebooks
 * and audiobooks without DRM, with what we know about each, then Kindle, Audible and Apple
 * Books, marked as locked to their own apps. Loads after the page, since the
 * first visit asks Open Library. The same card as the iPhone app (GET /api/v1/books/:id/copies).
 */
export async function GetACopyCard({ bookId }: { bookId: string }) {
  const card = (await getBookCopies(bookId))?.card;
  return card ? <GetACopyView card={card} /> : null;
}

export function GetACopyView({ card }: { card: GetACopy }) {
  const free = card.groups.filter((g) => !g.purchase);
  const shops = card.groups.filter((g) => g.purchase);
  const shopCount = shops.reduce((n, g) => n + g.links.length, 0);
  const shopList = (
    <>
      {shops.map((group) => (
        <Group key={group.key} group={group} />
      ))}
      <p className="border-t border-line pt-3 text-xs text-ink-faint">{card.purchaseFootnote}</p>
    </>
  );

  return (
    <Section
      id="copy"
      title="Get a copy"
      aside={!card.foldPurchases && shopCount > 0 ? <span className="text-xs text-ink-faint">Opens the store&apos;s site</span> : undefined}
    >
      {card.note && <Note note={card.note} />}
      {card.freeEbook && (
        <div className="flex flex-col gap-1.5">
          <StoreLink store={card.freeEbook.source} href={card.freeEbook.downloadUrl} rel="noopener noreferrer" className={buttonClasses({ className: "w-full" })}>
            Download the free ebook
          </StoreLink>
          <p className="text-center text-xs text-ink-muted">
            From{" "}
            <StoreLink store={card.freeEbook.source} href={card.freeEbook.pageUrl} target="_blank" rel="noopener noreferrer" className="underline underline-offset-2">
              {card.freeEbook.name}
            </StoreLink>
            . On your iPhone, open the file with Book Worms.
          </p>
        </div>
      )}
      {free.map((group) => (
        <Group key={group.key} group={group} />
      ))}
      {shopCount > 0 &&
        (card.foldPurchases ? (
          <details className="group/shops border-t border-line pt-3">
            <summary className="flex cursor-pointer list-none items-center justify-between text-sm font-semibold text-ink [&::-webkit-details-marker]:hidden">
              Buy another edition
              <span className="font-normal text-ink-faint">
                {shopCount} stores <span aria-hidden className="inline-block transition-transform group-open/shops:rotate-90">›</span>
              </span>
            </summary>
            <div className="mt-3 flex flex-col gap-3">{shopList}</div>
          </details>
        ) : (
          shopList
        ))}
    </Section>
  );
}

import type { ReactNode } from "react";
import { BorrowOffers, getBorrowOffers } from "@/components/lending-sections";
import { StoreRow } from "@/components/store-row";
import { StoreLink } from "@/components/usage-stats";
import { Badge } from "@/components/ui/badge";
import { buttonClasses } from "@/components/ui/button";
import type { CopyGroup, CopyLink, CopyNote, CopyTone, GetACopy } from "@/domain/get-a-copy";
import { STORE_NAMES, fromList } from "@/domain/usage-stats";
import { getBookCopies } from "@/lib/book-sources";
import { cn } from "@/lib/cn";
import { FoldArrow, MORE_ICON, MoreRow } from "./more-list";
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

function CopyRow({ link }: { link: CopyLink }) {
  return (
    <li>
      <StoreRow
        store={link.id}
        monogram={link.monogram}
        name={link.name}
        detail={link.detail}
        url={link.url}
        referral={link.referral}
        badge={
          <Badge tone={BADGE_TONE[link.tagTone]} className="shrink-0 whitespace-nowrap">
            {link.tagLabel}
          </Badge>
        }
      />
      {link.offer && (
        // Lined up under the store's name: part of its row, and quieter than it.
        <StoreLink
          store={fromList(STORE_NAMES, link.id, "other")}
          href={link.offer.url}
          target="_blank"
          rel="noopener sponsored"
          className="group -mt-2 flex min-h-11 flex-wrap items-center gap-x-1.5 pb-1 pl-12 text-xs text-ink-muted"
        >
          <span className="font-semibold text-accent underline-offset-2 group-hover:underline">{link.offer.label}</span>
          <span>{link.offer.detail}</span>
          <span className="sr-only">Opens in a new tab</span>
        </StoreLink>
      )}
    </li>
  );
}

const GroupTitle = ({ children }: { children: ReactNode }) => <h3 className="text-xs font-medium tracking-wide text-ink-faint uppercase">{children}</h3>;

function Group({ group }: { group: CopyGroup }) {
  return (
    <div className="flex flex-col gap-1">
      <GroupTitle>{group.title}</GroupTitle>
      {group.note && <Note note={group.note} />}
      <ul className="divide-y divide-line">
        {group.links.map((link) => (
          <CopyRow key={link.id} link={link} />
        ))}
      </ul>
    </div>
  );
}

/**
 * "Get a copy": a friend's paper copy to borrow, a free public-domain ebook when there is one, then Libby
 * and hoopla for borrowing with a library card, then stores that sell ebooks
 * and audiobooks without DRM, with what we know about each, then Kindle, Audible and Apple
 * Books, marked as locked to their own apps. Loads after the page, since the
 * first visit asks Open Library. The same card as the iPhone app (GET /api/v1/books/:id/copies).
 *
 * `as="card"` is for a book the reader hasn't started: a short card under the summary with
 * the first two stores, the rest behind "All N stores". `as="row"` is for a book they're
 * already reading or have read: one row in "More" that unfolds to everything. `stores` is off for
 * comics, which only have what friends would lend.
 */
export async function GetACopyCard({ bookId, as, stores, today }: { bookId: string; as: "card" | "row"; stores: boolean; today: string }) {
  const [copies, offers] = await Promise.all([stores ? getBookCopies(bookId) : null, getBorrowOffers(bookId)]);
  const card = copies?.card ?? null;
  if (!card && offers.length === 0) return null;
  const borrow = offers.length > 0 ? <BorrowOffers copies={offers} today={today} /> : null;
  if (as === "card") return <GetACopyView card={card} borrow={borrow} />;
  return (
    <MoreRow id="copy" icon={MORE_ICON.copy} label="Get a copy" value={borrow ? "A friend would lend it" : card && copyRowValue(card)}>
      {borrow}
      {card && <GetACopyBody card={card} short={false} />}
    </MoreRow>
  );
}

/** What the "Get a copy" row holds: "Free ebook and stores", "Stores and free copies", "Libraries and stores", and so on. Matches the iPhone row. */
function copyRowValue(card: GetACopy): string {
  const stores = card.groups.some((g) => g.purchase && g.links.length > 0);
  if (card.freeEbook) return stores ? "Free ebook and stores" : "Free ebook";
  const free = card.groups.some((g) => g.key === "free" && g.links.length > 0);
  if (free) return stores ? "Stores and free copies" : "Free copies";
  const library = card.groups.some((g) => g.key === "library" && g.links.length > 0);
  if (library) return stores ? "Libraries and stores" : "Libraries";
  return "Stores";
}

/** How many store rows the short card shows before "All N stores". */
const SHORT_STORES = 2;

export function GetACopyView({ card, borrow = null }: { card: GetACopy | null; borrow?: ReactNode }) {
  const shopCount = (card?.groups ?? []).filter((g) => g.purchase).reduce((n, g) => n + g.links.length, 0);
  return (
    <Section
      id="copy"
      title="Get a copy"
      aside={card && !card.foldPurchases && shopCount > 0 ? <span className="text-xs text-ink-faint">Opens the store&apos;s site</span> : undefined}
    >
      {borrow}
      {card && <GetACopyBody card={card} short />}
    </Section>
  );
}

function GetACopyBody({ card, short }: { card: GetACopy; short: boolean }) {
  const free = card.groups.filter((g) => !g.purchase);
  const shops = card.groups.filter((g) => g.purchase);
  const shopCount = shops.reduce((n, g) => n + g.links.length, 0);
  // The short card leads with the first stores, whichever groups they're in, and folds the rest.
  const lead = short && shopCount > SHORT_STORES ? shops.flatMap((g) => g.links).slice(0, SHORT_STORES) : null;
  const footnote = <p className="border-t border-line pt-3 text-xs text-ink-faint">{card.purchaseFootnote}</p>;
  const shopList = (
    <>
      {shops.map((group) => (
        <Group key={group.key} group={group} />
      ))}
      {footnote}
    </>
  );

  return (
    <>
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
            <summary className="flex min-h-11 cursor-pointer list-none items-center justify-between text-sm font-semibold text-ink [&::-webkit-details-marker]:hidden">
              Buy another edition
              <span className="flex items-center gap-1 font-normal text-ink-faint">
                {shopCount} stores <FoldArrow className="group-open/shops:rotate-90" />
              </span>
            </summary>
            <div className="mt-3 flex flex-col gap-3">{shopList}</div>
          </details>
        ) : lead ? (
          // Closed: the first stores. Open: the whole list takes their place.
          <div className="group/copy flex flex-col gap-3">
            <div className="flex flex-col gap-1 group-has-[details[open]]/copy:hidden">
              {/* Under the libraries, so the first stores don't read as more places to borrow. */}
              {free.length > 0 && <GroupTitle>Stores</GroupTitle>}
              <ul className="divide-y divide-line">
                {lead.map((link) => (
                  <CopyRow key={link.id} link={link} />
                ))}
              </ul>
            </div>
            <details className="group/shops">
              <summary className="flex min-h-11 cursor-pointer list-none items-center justify-between text-sm font-semibold text-accent [&::-webkit-details-marker]:hidden group-open/shops:hidden">
                All {shopCount} stores
                <FoldArrow />
              </summary>
              <div className="flex flex-col gap-3">
                {shops.map((group) => (
                  <Group key={group.key} group={group} />
                ))}
              </div>
            </details>
            {/* The note on prices and referrals stays in view beside the links it covers. */}
            {footnote}
          </div>
        ) : (
          shopList
        ))}
    </>
  );
}

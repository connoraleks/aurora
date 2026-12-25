import type { ReactNode } from "react";
import { StoreLink } from "@/components/usage-stats";
import { STORE_NAMES, fromList } from "@/domain/usage-stats";

/**
 * One store in a list of stores ("Get a copy", "Pick how to give it"): its letters, what it
 * sells and a note, and the arrow that says it opens the store's site. The same row as
 * StoreRowLabel in the iPhone app.
 */
export function StoreRow({
  store,
  monogram,
  name,
  detail,
  url,
  referral,
  badge,
}: {
  /** The store's id (src/domain/get-a-copy.ts), counted when followed. */
  store: string;
  monogram: string;
  name: ReactNode;
  detail: string;
  url: string;
  /** The link carries a referral code. */
  referral?: boolean;
  badge?: ReactNode;
}) {
  return (
    <StoreLink
      store={fromList(STORE_NAMES, store, "other")}
      href={url}
      target="_blank"
      // The referral programs must be able to see which site a click came from. The site's
      // Referrer-Policy sends them our address only, never the page.
      rel={referral ? "noopener sponsored" : "noopener noreferrer"}
      className="group flex items-center gap-3 py-2.5"
    >
      <span aria-hidden className="grid size-9 shrink-0 place-items-center rounded-xl border border-line bg-surface-sunken text-sm font-bold text-ink">
        {monogram}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="text-[15px] font-semibold text-ink underline-offset-2 group-hover:underline">{name}</span>
        <span className="text-xs text-ink-muted">{detail}</span>
      </span>
      {badge}
      <svg aria-hidden viewBox="0 0 24 24" className="size-4 shrink-0 text-ink-faint" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
        <path d="M8 16 16 8M9 8h7v7" />
      </svg>
      <span className="sr-only">Opens in a new tab</span>
    </StoreLink>
  );
}

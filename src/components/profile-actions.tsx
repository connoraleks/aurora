import Link from "next/link";
import { cn } from "@/lib/cn";
import { LibraryCardShare } from "./library-card";

/**
 * Your own page's two buttons, inside its header card: make it yours, and its library card
 * (which also shares the page's link). On a phone they are one slim row along the bottom of
 * the card, edge to edge; beside the name there's room for two small pills instead.
 */
export function ProfileActions({ username, displayName, timeZone }: { username: string; displayName: string; timeZone: string }) {
  return (
    // The row reaches the card's edges, over its padding; the card clips its corners.
    <div className="-mx-card -mb-card grid grid-cols-2 divide-x divide-line border-t border-line sm:mx-0 sm:mb-0 sm:flex sm:gap-2 sm:divide-x-0 sm:self-start sm:border-t-0">
      <Link href="/profile/customize" aria-label="Customize your page" className={profileActionClasses}>
        <ActionIcon>
          <path d="M14.6 3.6 20.4 9.4 13.8 13.6 10.4 10.2z" />
          <path d="M10.4 10.2 13.8 13.6 12.2 15.2 8.8 11.8z" />
          <path d="M9.9 12.9 4.6 17.2a1.7 1.7 0 1 0 2.2 2.2l4.3-5.3" />
        </ActionIcon>
        Customize
      </Link>
      <LibraryCardShare username={username} displayName={displayName} timeZone={timeZone} className={profileActionClasses}>
        <ActionIcon>
          <rect x="3" y="5" width="18" height="14" rx="2.5" />
          <circle cx="8.6" cy="10.4" r="1.7" />
          <path d="M5.9 15.4a2.8 2.8 0 0 1 5.4 0M14.4 9.6h3.4M14.4 12.4h3.4M14.4 15.2h3.4" />
        </ActionIcon>
        Library card
      </LibraryCardShare>
    </div>
  );
}

/** Half of the row on a phone; a small secondary pill from 640 px. */
const profileActionClasses = cn(
  "flex h-12 min-w-0 items-center justify-center gap-2 text-sm font-semibold text-ink transition-colors select-none hover:bg-surface-sunken active:bg-surface-sunken",
  // The card clips what hangs outside it, so the focus ring sits inside the half.
  "-outline-offset-4 sm:outline-offset-2",
  "sm:h-8 sm:rounded-full sm:border sm:border-line sm:bg-surface sm:px-3.5 sm:hover:border-line-strong",
);

function ActionIcon({ children }: { children: React.ReactNode }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className="size-[18px] shrink-0" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      {children}
    </svg>
  );
}

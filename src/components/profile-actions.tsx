import Link from "next/link";
import { cn } from "@/lib/cn";
import { LibraryCardShare } from "./library-card";

/**
 * Your own page's two buttons, inside its header card: make it yours, and its library card
 * (which also shares the page's link). On a phone they are one slim row along the bottom of
 * the card, edge to edge; beside the name there's room for two small pills instead.
 */
export function ProfileActions({
  username,
  displayName,
  timeZone,
  publicPage,
  shelfVisibility,
}: {
  username: string;
  displayName: string;
  timeZone: string;
  /** For the library card's "Let anyone open my page". */
  publicPage: boolean | null;
  shelfVisibility: string;
}) {
  return (
    // The row reaches the card's edges, over its padding; the card clips its corners.
    <div className="-mx-card -mb-card grid grid-cols-2 divide-x divide-line border-t border-line sm:mx-0 sm:mb-0 sm:flex sm:gap-2 sm:divide-x-0 sm:self-start sm:border-t-0">
      <Link href="/profile/customize" aria-label="Customize your page" className={profileActionClasses}>
        <ActionIcon>
          <path d="M9.8 12 18.4 3.7a1.35 1.35 0 0 1 1.9 1.9L12 14.2" />
          <path d="M9.8 12c-2.7-.3-4.4 1.2-4.6 3.5-.1 1.7-.8 2.8-2.2 3.6 3.7 1.5 8.8.8 9-4.9z" />
        </ActionIcon>
        Customize
      </Link>
      <LibraryCardShare
        username={username}
        displayName={displayName}
        timeZone={timeZone}
        publicPage={publicPage}
        shelfVisibility={shelfVisibility}
        className={profileActionClasses}
      >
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
  // The card clips what hangs outside it, so the focus ring sits inside the half and follows
  // the card's round corner (28 px less its border).
  "-outline-offset-4 sm:outline-offset-2 first:rounded-bl-[27px] last:rounded-br-[27px]",
  "sm:h-8 sm:rounded-full! sm:border sm:border-line sm:bg-surface sm:px-3.5 sm:hover:border-line-strong",
);

function ActionIcon({ children }: { children: React.ReactNode }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className="size-[18px] shrink-0" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      {children}
    </svg>
  );
}

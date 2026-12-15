"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useBadges } from "@/components/notification-badges";
import { MAIN_TABS, MAIN_TAB_LABELS, activeTab, socialHasUnread, tabHref } from "@/domain/nav";
import { cn } from "@/lib/cn";

/**
 * Home, Library, Social, You: the same four as the iPhone app's tab bar. `me` is your
 * username, which is where You goes.
 */
export function NavLinks({ mobile = false, me }: { mobile?: boolean; me?: string }) {
  const pathname = usePathname();
  const badges = useBadges();
  const current = activeTab(pathname, me);
  // A dot, no number, when a club or a friend has something new.
  const socialDot = socialHasUnread(badges);
  return (
    <ul className={cn("glass flex rounded-full p-1 shadow-md", mobile ? "justify-between" : "gap-0.5")}>
      {MAIN_TABS.map((tab) => {
        const active = tab === current;
        return (
          <li key={tab}>
            <Link
              href={tabHref(tab, me)}
              aria-current={active ? "page" : undefined}
              className={cn(
                "relative block rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
                // 44px tall under the thumb.
                mobile && "px-4 py-3",
                active ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              {MAIN_TAB_LABELS[tab]}
              {tab === "social" && socialDot && (
                <>
                  <span aria-hidden className="absolute top-1 right-1.5 size-2 rounded-full bg-accent ring-2 ring-bg" />
                  <span className="sr-only">, new</span>
                </>
              )}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

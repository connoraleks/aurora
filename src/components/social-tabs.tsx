"use client";

import Link from "next/link";
import { CountBadge, useBadges } from "@/components/notification-badges";
import { socialUnread, type SocialSection } from "@/domain/nav";
import { cn } from "@/lib/cn";

const tabs: { id: SocialSection; href: string; label: string }[] = [
  { id: "friends", href: "/friends", label: "Friends" },
  { id: "clubs", href: "/clubs", label: "Clubs" },
];

/**
 * Social's two halves: your friends (where it opens), and your clubs. Each shows how many new things wait
 * there, so the dot on the Social tab always leads somewhere. Same switch as the iPhone
 * app's Social tab (SocialSwitch).
 */
export function SocialTabs({ active }: { active: SocialSection }) {
  const unread = socialUnread(useBadges());
  return (
    <nav aria-label="Social" className="mb-5">
      <ul className="glass inline-flex rounded-full p-1">
        {tabs.map((t) => {
          // Opening Friends marks it read, so its count would only flash on the way in.
          const count = active === t.id && t.id === "friends" ? 0 : unread[t.id];
          return (
            <li key={t.id}>
              <Link
                href={t.href}
                aria-current={active === t.id ? "page" : undefined}
                className={cn(
                  "flex min-h-11 items-center gap-1.5 rounded-full px-5 text-sm font-medium transition-colors sm:min-h-9",
                  active === t.id ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
                )}
              >
                {t.label}
                {count > 0 && (
                  <>
                    <CountBadge count={count} />
                    <span className="sr-only">new</span>
                  </>
                )}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

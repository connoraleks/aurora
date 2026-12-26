"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef } from "react";
import { CountBadge, useBadges } from "@/components/notification-badges";
import { countRose, needsReload } from "@/domain/freshness";
import { socialUnread, type SocialSection } from "@/domain/nav";
import { cn } from "@/lib/cn";

const tabs: { id: SocialSection; href: string; label: string }[] = [
  { id: "friends", href: "/friends", label: "Friends" },
  { id: "clubs", href: "/clubs", label: "Clubs" },
  { id: "messages", href: "/messages", label: "Messages" },
];

/**
 * Social's three parts: your friends (where it opens), your clubs and your messages. Each shows how
 * many new things wait there, so the dot on the Social tab always leads somewhere. Same switch as the iPhone
 * app's Social tab (SocialSwitch).
 */
export function SocialTabs({ active }: { active: SocialSection }) {
  const unread = socialUnread(useBadges());
  // Messages keeps itself current (messages/use-inbox.ts).
  useFreshSocial(active === "messages" ? 0 : unread[active]);
  return (
    <nav aria-label="Social" className="mb-5">
      {/* The widths below are in rem, so larger browser text gets the tighter tabs too. When even
          those don't fit, the last one takes a second line, which this corner suits as well. */}
      <ul className="glass inline-flex flex-wrap rounded-2xl p-1">
        {tabs.map((t) => {
          // Opening Friends marks it read, so its count would only flash on the way in.
          const count = active === t.id && t.id === "friends" ? 0 : unread[t.id];
          return (
            <li key={t.id}>
              <Link
                href={t.href}
                aria-current={active === t.id ? "page" : undefined}
                className={cn(
                  "flex min-h-11 items-center gap-1 rounded-full px-2 text-sm font-medium transition-colors min-[22.5rem]:gap-1.5 min-[22.5rem]:px-3.5 min-[25rem]:px-5 sm:min-h-9",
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

/**
 * Keeps an open Social page current without a reload: when the browser tab comes back to the
 * front (unless the page loaded moments ago), and when this part's count goes up (a friend
 * request, a club invite). Moving between pages already loads them fresh. Same rule as the
 * iPhone app's Social tab (Freshness.swift).
 */
function useFreshSocial(count: number) {
  const router = useRouter();
  const loadedAt = useRef<number | null>(null);
  const lastCount = useRef<number | null>(null);

  useEffect(() => {
    loadedAt.current = Date.now();
    const onVisible = () => {
      if (document.visibilityState !== "visible" || !needsReload(loadedAt.current, Date.now())) return;
      loadedAt.current = Date.now();
      router.refresh();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => document.removeEventListener("visibilitychange", onVisible);
  }, [router]);

  useEffect(() => {
    const rose = countRose(lastCount.current, count);
    lastCount.current = count;
    if (!rose) return;
    loadedAt.current = Date.now();
    router.refresh();
  }, [count, router]);
}

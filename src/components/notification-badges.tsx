"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from "react";
import { browserClient } from "@/lib/supabase/lazy-client";
import { cn } from "@/lib/cn";

export interface Badges {
  unread: number;
  friends: number;
  clubs: Record<string, number>;
  messages: number;
}

const NONE: Badges = { unread: 0, friends: 0, clubs: {}, messages: 0 };

const BadgesContext = createContext<Badges>(NONE);

export const useBadges = () => useContext(BadgesContext);

/**
 * Unread counts for the bell and the nav. Starts from the server's numbers, then refreshes
 * every minute, when the tab comes back into view, and on every navigation.
 */
export function NotificationBadgesProvider({ initial, children }: { initial: Badges; children: ReactNode }) {
  const [badges, setBadges] = useState(initial);
  const pathname = usePathname();

  // New numbers from the server (after a navigation) replace ours.
  const [seenInitial, setSeenInitial] = useState(initial);
  if (initial !== seenInitial) {
    setSeenInitial(initial);
    setBadges(initial);
  }

  const refresh = useCallback(async () => {
    const supabase = await browserClient().catch(() => null);
    if (!supabase) return;
    const { data, error } = await supabase.rpc("notification_badges");
    if (!error && data) setBadges({ ...NONE, ...(data as Partial<Badges>) });
  }, []);

  useEffect(() => {
    const timer = window.setInterval(() => {
      if (document.visibilityState === "visible") void refresh();
    }, 60_000);
    const onVisible = () => {
      if (document.visibilityState === "visible") void refresh();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [refresh]);

  // Opening a discussion or the friends page marks things read on the server.
  useEffect(() => {
    const t = window.setTimeout(() => void refresh(), 1500);
    return () => window.clearTimeout(t);
  }, [pathname, refresh]);

  return <BadgesContext.Provider value={badges}>{children}</BadgesContext.Provider>;
}

export function CountBadge({ count, className }: { count: number; className?: string }) {
  if (count <= 0) return null;
  return (
    <span
      className={cn(
        "inline-flex min-w-[1.15rem] items-center justify-center rounded-full bg-accent px-1 text-[0.7rem] leading-[1.15rem] font-semibold text-accent-ink tabular-nums",
        className,
      )}
    >
      {count > 99 ? "99+" : count}
    </span>
  );
}

/** The header bell. */
export function NotificationBell() {
  const { unread } = useBadges();
  const pathname = usePathname();
  const active = pathname === "/notifications";
  return (
    <Link
      href="/notifications"
      aria-label={unread > 0 ? `Notifications, ${unread} unread` : "Notifications"}
      aria-current={active ? "page" : undefined}
      className={cn(
        "relative grid size-(--icon-target) place-items-center rounded-full text-ink-muted transition-colors hover:text-ink",
        active && "text-ink",
      )}
    >
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" className="size-(--icon-glyph)" aria-hidden>
        <path d="M6 8a6 6 0 1 1 12 0c0 7 3 9 3 9H3s3-2 3-9" />
        <path d="M10.3 21a1.94 1.94 0 0 0 3.4 0" />
      </svg>
      <CountBadge count={unread} className="absolute -top-0.5 -right-0.5" />
    </Link>
  );
}

"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { type MouseEvent, useEffect, useLayoutEffect, useRef, useState } from "react";
import { useBadges } from "@/components/notification-badges";
import { MAIN_TABS, MAIN_TAB_LABELS, activeTab, socialHasUnread, tabHref, tabTap } from "@/domain/nav";
import { cn } from "@/lib/cn";
import { opensElsewhere, scrollToTop } from "@/lib/scroll-to-top";

/**
 * Home, Library, Social, You: the same four as the iPhone app's tab bar. `me` is your
 * username, which is where You goes; `photo` is your profile photo, shown beside "You"
 * when you have one (the iPhone tab bar shows it in place of the person icon).
 */
export function NavLinks({ mobile = false, me, photo }: { mobile?: boolean; me?: string; photo?: string | null }) {
  const pathname = usePathname();
  const badges = useBadges();
  const onPage = activeTab(pathname, me);
  // The pill leaves for the tab you tapped right away, before its page has loaded, so a tap
  // never looks ignored. Once the address changes, the address decides again.
  const [tapped, setTapped] = useState<{ tab: (typeof MAIN_TABS)[number]; from: string } | null>(null);
  const current = tapped && tapped.from === pathname ? tapped.tab : onPage;
  // One pill that slides between the tabs, measured from the tab it sits under. Until it has
  // been measured (the first paint, or no JavaScript) the tab draws its own.
  const list = useRef<HTMLUListElement>(null);
  const [pill, setPill] = useState<{ left: number; width: number } | null>(null);
  const [slides, setSlides] = useState(false);
  useLayoutEffect(() => {
    const ul = list.current;
    if (!ul) return;
    const place = () => {
      const li = ul.querySelector<HTMLElement>("[data-current]");
      setPill(li ? { left: li.offsetLeft, width: li.offsetWidth } : null);
    };
    place();
    const watch = new ResizeObserver(place);
    watch.observe(ul);
    return () => watch.disconnect();
  }, [current, photo]);
  // Slide only after it has been drawn in place once.
  useEffect(() => {
    const id = requestAnimationFrame(() => setSlides(true));
    return () => cancelAnimationFrame(id);
  }, []);
  // A dot, no number, when a club or a friend has something new.
  const socialDot = socialHasUnread(badges);
  return (
    <ul ref={list} className={cn("glass relative flex rounded-full p-1 shadow-md", mobile ? "justify-between" : "gap-0.5")}>
      {pill && (
        <li
          aria-hidden
          className={cn("absolute inset-y-1 rounded-full bg-primary", slides && "transition-[left,width] duration-300 ease-arrive")}
          style={{ left: pill.left, width: pill.width }}
        />
      )}
      {MAIN_TABS.map((tab) => {
        const active = tab === current;
        return (
          <li key={tab} data-current={active ? "" : undefined} className="relative">
            <Link
              href={tabHref(tab, me)}
              onClick={(e: MouseEvent) => {
                if (opensElsewhere(e) || e.defaultPrevented) return;
                if (tabTap(tab, pathname, window.scrollY > 0, me) === "link") {
                  if (tab !== onPage) setTapped({ tab, from: pathname });
                  return;
                }
                e.preventDefault();
                scrollToTop();
              }}
              aria-current={active ? "page" : undefined}
              className={cn(
                "relative flex items-center gap-1.5 rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
                // The photo takes the room of the left padding, so the pill keeps its size.
                tab === "you" && photo && (mobile ? "pl-2" : "pl-1.5"),
                // 44px tall under the thumb.
                mobile && "px-3 py-3 max-[389px]:px-2.5",
                active ? cn("text-primary-ink", !pill && "bg-primary") : "text-ink-muted hover:text-ink",
              )}
            >
              {tab === "you" && photo && (
                // eslint-disable-next-line @next/next/no-img-element -- photos come from the project's storage
                <img
                  src={photo}
                  alt=""
                  referrerPolicy="no-referrer"
                  className={cn(
                    "size-5 shrink-0 rounded-full object-cover ring-1",
                    active ? "ring-primary-ink/60" : "ring-line",
                  )}
                />
              )}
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

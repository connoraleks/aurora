"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { popupFirst, popupOrder, releaseLabel, releasesToShow, type WhatsNewIcon, type WhatsNewItem, type WhatsNewRelease, type WhatsNewTarget } from "@/domain/whats-new";
import { Button } from "./ui/button";
import { useDialogFocus } from "./ui/use-dialog-focus";

/** Remembered per browser, like the iPhone app remembers it per phone. */
export const WHATS_NEW_SEEN_KEY = "whatsNew.seen";

const HREF: Record<WhatsNewTarget, string> = {
  home: "/home",
  library: "/shelf",
  discover: "/shelf/discover",
  import: "/shelf/import",
  "find-book": "/search?type=books",
  search: "/search",
  clubs: "/clubs",
  friends: "/friends",
  messages: "/messages",
  league: "/friends/league",
  stats: "/stats",
  goals: "/goals",
  settings: "/settings",
  "make-it-yours": "/make-it-yours",
};

const ICON: Record<WhatsNewIcon, string> = {
  sparkles: "M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9zM19 15l.8 2.2L22 18l-2.2.8L19 21l-.8-2.2L16 18l2.2-.8z",
  download: "M12 3v12m0 0l-4-4m4 4l4-4M5 21h14",
  check: "M5 12l4 4L19 6",
  people: "M16 11a3 3 0 100-6 3 3 0 000 6zM8 13a3 3 0 100-6 3 3 0 000 6zM2 20c0-3 3-5 6-5s6 2 6 5M14 15c3 0 6 1.5 6 5",
  list: "M4 5h16M4 10h16M4 15h10M4 20h7",
  bolt: "M13 2L4 14h7l-1 8 9-12h-7z",
  book: "M4 5a2 2 0 012-2h13v16H6a2 2 0 00-2 2zM4 5v16",
  star: "M12 3l2.6 5.6 6 .7-4.5 4.1 1.2 6L12 16.5 6.7 19.4l1.2-6L3.4 9.3l6-.7z",
  chart: "M4 20V10M10 20V4M16 20v-7M22 20H2",
  search: "M11 18a7 7 0 100-14 7 7 0 000 14zM20 20l-3.5-3.5",
};

/** The list of features in one release: icon, name, how-to and a button to the feature. */
export function WhatsNewItems({ items, onFollow, columns = false }: { items: WhatsNewItem[]; onFollow?: () => void; columns?: boolean }) {
  return (
    <ul className={columns ? "grid grid-cols-1 gap-3 sm:grid-cols-2" : "flex flex-col gap-3"}>
      {items.map((item) => (
        <li key={item.title} className="flex gap-3 rounded-2xl border border-line bg-surface-sunken/40 p-3.5">
          <span aria-hidden className="flex size-10 flex-none items-center justify-center rounded-xl bg-accent-soft text-accent">
            <svg viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
              <path d={ICON[item.icon]} />
            </svg>
          </span>
          <div className="min-w-0">
            <p className="font-semibold text-ink">{item.title}</p>
            <p className="mt-0.5 text-sm leading-snug text-ink-muted">{item.how}</p>
            {item.action && (
              <Link href={HREF[item.action.to]} onClick={onFollow} className="mt-1.5 inline-block text-sm font-semibold text-accent hover:text-accent-hover">
                {item.action.label} ›
              </Link>
            )}
          </div>
        </li>
      ))}
    </ul>
  );
}

const listeners = new Set<() => void>();
function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
function markSeen(id: string) {
  localStorage.setItem(WHATS_NEW_SEEN_KEY, id);
  listeners.forEach((l) => l());
}

let held = false;
/** Make it yours was opened: one of the two a visit, so the pop-up waits until the page next loads. */
export function holdWhatsNew() {
  held = true;
  listeners.forEach((l) => l());
}

/**
 * Pops up once after a deploy with new features: everything the reader hasn't seen in this
 * browser, from after they joined. The first few are listed and "Show N more" opens the rest,
 * so a visit after a busy week still tells about all of it. Settings and the account menu
 * reopen the whole list at /whats-new.
 */
export function WhatsNewPopup({ releases, joinedAt }: { releases: WhatsNewRelease[]; joinedAt: string | null }) {
  // Undefined on the server and until the browser has read what this device has seen.
  const seenId = useSyncExternalStore(subscribe, () => localStorage.getItem(WHATS_NEW_SEEN_KEY), () => undefined);
  const waits = useSyncExternalStore(subscribe, () => held, () => false);
  const onWalkthrough = usePathname() === "/make-it-yours";
  const unseen = seenId === undefined || waits || onWalkthrough ? [] : releasesToShow(releases, { seenId, joinedAt });
  const newest = unseen[0] ?? null;
  const [all, setAll] = useState(false);
  const dialog = useRef<HTMLDivElement>(null);
  const rest = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, newest !== null);

  useEffect(() => {
    if (!newest) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") markSeen(newest.id);
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [newest]);

  // "Show N more" goes away when it is pressed: reading carries on at the first of the rest.
  useEffect(() => {
    if (all) rest.current?.focus();
  }, [all]);

  if (!newest) return null;

  const close = () => markSeen(newest.id);
  const items = popupOrder(unseen.flatMap((release) => release.items));
  const first = popupFirst(items.length);

  return (
    <div
      className="fixed inset-0 z-40 flex animate-fade-in items-end justify-center bg-bg/70 backdrop-blur-sm sm:items-center sm:p-6"
      onClick={(event) => {
        if (event.target === event.currentTarget) close();
      }}
    >
      <div
        ref={dialog}
        role="dialog"
        aria-modal="true"
        aria-labelledby="whats-new-title"
        // Focus lands on the pop-up itself, so a screen reader starts at its title.
        tabIndex={-1}
        data-autofocus
        className="glass flex max-h-[92dvh] w-full max-w-2xl animate-rise-in flex-col rounded-t-3xl px-5 pt-6 pb-[max(1.25rem,env(safe-area-inset-bottom))] shadow-[var(--shadow-md)] sm:rounded-3xl sm:px-8 sm:pt-8 sm:pb-7"
      >
        <div className="flex items-start justify-between gap-4">
          <div>
            <p className="text-xs font-medium tracking-[0.08em] text-ink-muted uppercase">Updated {releaseLabel(newest)}</p>
            <h2 id="whats-new-title" className="mt-1 font-display text-3xl font-semibold text-ink">What&apos;s new</h2>
            <p className="mt-1 text-sm text-ink-muted">A few things worth trying since your last visit.</p>
          </div>
          <button
            type="button"
            onClick={close}
            aria-label="Close"
            className="flex size-11 flex-none items-center justify-center rounded-full bg-surface-sunken text-ink hover:bg-surface-raised"
          >
            <svg aria-hidden viewBox="0 0 16 16" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
              <path d="M4 4l8 8M12 4l-8 8" />
            </svg>
          </button>
        </div>
        <div className="-mx-1 mt-5 overflow-y-auto px-1">
          <WhatsNewItems items={items.slice(0, first)} onFollow={close} columns />
          {first < items.length &&
            (all ? (
              <div ref={rest} tabIndex={-1} className="mt-3 animate-settle-in">
                <WhatsNewItems items={items.slice(first)} onFollow={close} columns />
              </div>
            ) : (
              <div className="mt-3 flex justify-center">
                <Button variant="ghost" onClick={() => setAll(true)}>
                  Show {items.length - first} more
                </Button>
              </div>
            ))}
        </div>
        <div className="mt-5 flex justify-end">
          <Button size="lg" onClick={close} className="w-full sm:w-auto">
            Got it
          </Button>
        </div>
      </div>
    </div>
  );
}

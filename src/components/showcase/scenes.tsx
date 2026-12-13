import { RingStack } from "@/components/daily-rings";
import { BookCover } from "@/components/ui/book-cover";
import type { Ring } from "@/domain/rings";
import { cn } from "@/lib/cn";
import { Phone } from "./phone";

/*
 * Concept-art screens for the signed-out showcase. Books and people are made up, so the page
 * never shows anyone's real reading or someone else's cover art.
 */

export const BOOKS: Record<string, { title: string; authors: string[] }> = {
  lantern: { title: "The Lantern Keeper", authors: ["Mara Ellison"] },
  orchard: { title: "The Glass Orchard", authors: ["Theo Vance"] },
  rivers: { title: "A Map of Quiet Rivers", authors: ["Ines Calder"] },
  pines: { title: "Hollow Pines", authors: ["R. J. Okafor"] },
  salt: { title: "Salt and Starlight", authors: ["June Hartley"] },
  ember: { title: "Ember Season", authors: ["Cal Whitmore"] },
};

const RINGS: Ring[] = [
  { key: "today", label: "Today", value: 16, target: 20, fraction: 0.8, closed: false, caption: "16 of 20 pages" },
  { key: "week", label: "This week", value: 4, target: 5, fraction: 0.8, closed: false, caption: "4 of 5 days" },
  { key: "streak", label: "Streak", value: 12, target: 14, fraction: 12 / 14, closed: false, caption: "12 days" },
];

function Bar({ value, className }: { value: number; className?: string }) {
  return (
    <span className={cn("block h-1.5 overflow-hidden rounded-full bg-surface-sunken", className)}>
      <span className="block h-full rounded-full bg-aurora" style={{ width: `${value}%` }} />
    </span>
  );
}

/** A home screen with Book Worms widgets. */
export function WidgetsScene({ className }: { className?: string }) {
  return (
    <Phone
      className={className}
      label="An iPhone home screen with Book Worms widgets: continue reading with a plus button to log pages, today's rings, and a shelf of this year's books."
      screenClassName="bg-[radial-gradient(circle_at_20%_10%,var(--glow-1),transparent_55%),radial-gradient(circle_at_90%_70%,var(--glow-2),transparent_55%)]"
    >
      <div className="grid flex-1 auto-rows-min grid-cols-2 gap-3 px-4 pt-4">
        <div className="col-span-2 flex gap-3 rounded-[1.4rem] bg-surface-raised p-3 shadow-md">
          <BookCover {...BOOKS.lantern} className="w-14" />
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <p className="text-[9px] font-semibold tracking-[0.14em] text-ink-faint uppercase">Continue reading</p>
            <p className="font-display text-xs leading-tight font-semibold text-ink">The Lantern Keeper</p>
            <Bar value={62} className="mt-1" />
            <div className="mt-auto flex items-center justify-between text-[9px] text-ink-muted">
              <span>🔥 12 days</span>
              <span className="flex size-7 items-center justify-center rounded-full bg-primary text-sm font-semibold text-primary-ink">
                +
              </span>
            </div>
          </div>
        </div>
        <div className="flex aspect-square flex-col items-center justify-center gap-1 rounded-[1.4rem] bg-surface-raised shadow-md">
          <RingStack rings={RINGS} size={70} />
          <p className="text-[9px] text-ink-muted">16 of 20 pages</p>
        </div>
        <div className="flex aspect-square flex-col justify-end gap-1 rounded-[1.4rem] bg-surface-raised p-2.5 shadow-md">
          <div className="flex h-14 items-end gap-[3px]">
            {[80, 64, 92, 70, 86, 58, 76, 88, 66].map((h, i) => (
              <span
                key={i}
                className="w-full rounded-t-[2px] bg-aurora"
                style={{ height: `${h}%`, opacity: 0.55 + (i % 3) * 0.15 }}
              />
            ))}
          </div>
          <span className="h-1 rounded-full bg-line-strong" />
          <p className="text-[9px] text-ink-muted">18 books in 2026</p>
        </div>
        <div className="col-span-2 mt-1 grid grid-cols-4 gap-4 px-1">
          {Array.from({ length: 8 }, (_, i) => (
            <span key={i} className="aspect-square rounded-[0.9rem] bg-surface-raised opacity-70" />
          ))}
        </div>
      </div>
      <div className="mx-3 mb-3 grid grid-cols-4 gap-4 rounded-[1.6rem] bg-surface p-3">
        {Array.from({ length: 4 }, (_, i) => (
          <span key={i} className="aspect-square rounded-[0.9rem] bg-surface-raised" />
        ))}
      </div>
    </Phone>
  );
}

/** Lock screen with Book Worms notifications. */
export function NotificationsScene({ className }: { className?: string }) {
  const items = [
    { title: "Thursday Night Readers", body: "Meeting tomorrow at 7 PM. Up to chapter 14.", when: "now" },
    { title: "Priya cheered you on", body: "“You’re flying through The Lantern Keeper!”", when: "12m" },
    { title: "New pick is in", body: "Salt and Starlight won the vote. Happy reading!", when: "1h" },
  ];
  return (
    <Phone
      className={className}
      time=""
      label="A lock screen with three Book Worms notifications: a meeting reminder, a cheer from a friend, and the result of the club vote."
      screenClassName="bg-[radial-gradient(circle_at_30%_20%,var(--glow-2),transparent_60%),radial-gradient(circle_at_80%_90%,var(--glow-1),transparent_55%)]"
    >
      <div className="flex flex-1 flex-col items-center px-3 pt-6">
        <p className="text-xs font-semibold text-ink-muted">Saturday, December 13</p>
        <p className="font-display text-6xl leading-none font-semibold text-ink">9:41</p>
        <div className="mt-auto mb-10 flex w-full flex-col gap-2">
          {items.map((n) => (
            <div key={n.title} className="flex gap-2.5 rounded-2xl bg-surface-raised/90 p-2.5 shadow-md">
              <span className="mt-0.5 size-7 shrink-0 rounded-[0.5rem] bg-aurora" />
              <div className="min-w-0 flex-1 text-[10px] leading-snug">
                <p className="flex justify-between">
                  <b className="text-ink">{n.title}</b>
                  <span className="text-ink-faint">{n.when}</span>
                </p>
                <p className="text-ink-muted">{n.body}</p>
              </div>
            </div>
          ))}
        </div>
      </div>
    </Phone>
  );
}

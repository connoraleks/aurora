import { AchievementStamp } from "@/components/achievement-stamp";
import { RingStack } from "@/components/daily-rings";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import type { Ring } from "@/domain/rings";
import { cn } from "@/lib/cn";
import { Phone, TabBar } from "./phone";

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

function Chip({ children, active = false }: { children: React.ReactNode; active?: boolean }) {
  return (
    <span
      className={cn(
        "rounded-full px-2.5 py-1 text-[10px] font-semibold whitespace-nowrap",
        active ? "bg-primary text-primary-ink" : "border border-line text-ink-muted",
      )}
    >
      {children}
    </span>
  );
}

/** Home: continue reading with one-tap logging, today's rings, friends reading now. */
export function HomeScene({ className }: { className?: string }) {
  return (
    <Phone
      className={className}
      label="The Book Worms home screen: continue reading The Lantern Keeper at 62 percent, one-tap buttons to log pages, today's reading rings and friends reading now."
    >
      <div className="relative flex flex-1 flex-col gap-3 overflow-hidden px-4 pt-2">
        <span className="pointer-events-none absolute -top-10 -left-10 size-56 rounded-full bg-accent-soft blur-2xl" />
        <p className="relative text-[10px] font-semibold tracking-[0.14em] text-ink-faint uppercase">Good evening, Sam</p>
        <div className="relative flex gap-3 rounded-2xl border border-line bg-surface p-3">
          <BookCover {...BOOKS.lantern} className="w-24" />
          <div className="flex min-w-0 flex-1 flex-col gap-1.5">
            <p className="font-display text-sm leading-tight font-semibold text-ink">The Lantern Keeper</p>
            <p className="text-[10px] text-ink-muted">Page 248 of 400 · 2h 10m left</p>
            <Bar value={62} />
            <div className="mt-1 flex gap-1.5">
              <Chip active>+10</Chip>
              <Chip>+20</Chip>
            </div>
          </div>
        </div>
        <div className="relative flex items-center gap-3 rounded-2xl border border-line bg-surface p-3">
          <RingStack rings={RINGS} size={64} />
          <div className="flex flex-col gap-1 text-[10px]">
            <span className="text-ink">
              <b>Today</b> <span className="text-ink-muted">16 of 20 pages</span>
            </span>
            <span className="text-ink">
              <b>This week</b> <span className="text-ink-muted">4 of 5 days</span>
            </span>
            <span className="text-ink">
              <b>Streak</b> <span className="text-ink-muted">12 days</span>
            </span>
          </div>
        </div>
        <p className="relative text-[10px] font-semibold tracking-[0.14em] text-ink-faint uppercase">Reading now</p>
        <div className="relative flex flex-col gap-2">
          {[
            { name: "Priya Shah", book: BOOKS.orchard, at: "Chapter 9" },
            { name: "Leo Martins", book: BOOKS.rivers, at: "1h 20m in" },
          ].map((f) => (
            <div key={f.name} className="flex items-center gap-2 rounded-xl border border-line bg-surface px-2.5 py-2">
              <Avatar name={f.name} size="sm" />
              <div className="min-w-0 flex-1 text-[10px] leading-tight">
                <p className="font-semibold text-ink">{f.name.split(" ")[0]}</p>
                <p className="truncate text-ink-muted">
                  {f.book.title} · {f.at}
                </p>
              </div>
              <span className="rounded-full bg-accent-soft px-2 py-1 text-[10px] font-semibold text-accent">Cheer</span>
            </div>
          ))}
        </div>
      </div>
      <TabBar active="Home" />
    </Phone>
  );
}

/** The one logging sheet every format shares. */
export function LogScene({ className }: { className?: string }) {
  return (
    <Phone
      className={className}
      label="Logging an audiobook: the same sheet takes pages, percent, listening time or chapter, here 4 hours 12 minutes of 9 hours 40."
    >
      <div className="relative flex flex-1 flex-col overflow-hidden">
        <div className="flex flex-col items-center gap-2 px-4 pt-6 opacity-60">
          <BookCover {...BOOKS.rivers} className="w-24" />
        </div>
        <div className="absolute inset-x-0 bottom-0 flex flex-col gap-3 rounded-t-[1.75rem] border-t border-line-strong bg-surface-raised px-4 pt-3 pb-6 shadow-md">
          <span className="mx-auto h-1 w-9 rounded-full bg-line-strong" />
          <p className="font-display text-base font-semibold text-ink">Log reading</p>
          <p className="-mt-2 text-[10px] text-ink-muted">A Map of Quiet Rivers · Audiobook</p>
          <div className="grid grid-cols-4 gap-1 rounded-full bg-surface-sunken p-1 text-center text-[10px] font-semibold">
            {["Pages", "%", "Time", "Chapter"].map((m) => (
              <span key={m} className={cn("rounded-full py-1.5", m === "Time" ? "bg-primary text-primary-ink" : "text-ink-muted")}>
                {m}
              </span>
            ))}
          </div>
          <div className="flex items-end justify-center gap-1 py-1 font-display text-ink">
            <span className="text-4xl font-semibold">4</span>
            <span className="pb-1 text-sm text-ink-muted">h</span>
            <span className="ml-2 text-4xl font-semibold">12</span>
            <span className="pb-1 text-sm text-ink-muted">m</span>
          </div>
          <Bar value={43} />
          <p className="text-center text-[10px] text-ink-muted">of 9h 40m · Chapter 14, “The Weir”</p>
          <span className="rounded-full bg-primary py-2.5 text-center text-xs font-semibold text-primary-ink">Save progress</span>
        </div>
      </div>
    </Phone>
  );
}

/** Club discussion where comments past your page stay locked. */
export function DiscussionScene({ className }: { className?: string }) {
  return (
    <Phone
      className={className}
      label="Spoiler-safe club discussion: comments up to your place in the book are readable, and three comments further ahead stay locked until you reach 68 percent."
    >
      <div className="flex flex-1 flex-col gap-2.5 overflow-hidden px-4 pt-2">
        <p className="text-[10px] font-semibold tracking-[0.14em] text-ink-faint uppercase">Thursday Night Readers</p>
        <p className="-mt-1 font-display text-base font-semibold text-ink">Discussion</p>
        <div className="flex items-center gap-2 rounded-xl bg-accent-soft px-3 py-2 text-[10px] text-ink">
          <span className="font-semibold text-accent">You’re at 54%</span>
          <span className="text-ink-muted">· nothing past here is shown</span>
        </div>
        {[
          { name: "Priya Shah", at: "Ch. 6", body: "The lighthouse letters are breaking my heart." },
          { name: "Leo Martins", at: "Ch. 8", body: "I did not see the brother coming back. Did anyone?" },
          { name: "Ana Reyes", at: "Ch. 11", body: "Okay the storm chapter. Speechless." },
        ].map((c) => (
          <div key={c.name} className="flex gap-2 rounded-xl border border-line bg-surface p-2.5">
            <Avatar name={c.name} size="sm" />
            <div className="min-w-0 text-[10px] leading-snug">
              <p>
                <b className="text-ink">{c.name.split(" ")[0]}</b> <span className="text-ink-faint">at {c.at}</span>
              </p>
              <p className="text-ink">{c.body}</p>
            </div>
          </div>
        ))}
        <div className="relative overflow-hidden rounded-xl border border-dashed border-line-strong p-2.5">
          <div className="flex flex-col gap-1.5 blur-[3px]">
            <span className="h-2 w-3/4 rounded bg-line-strong" />
            <span className="h-2 w-1/2 rounded bg-line-strong" />
            <span className="h-2 w-2/3 rounded bg-line-strong" />
          </div>
          <p className="absolute inset-0 flex items-center justify-center gap-1.5 text-[10px] font-semibold text-ink">
            <span aria-hidden>🔒</span> 3 comments unlock at 68%
          </p>
        </div>
      </div>
      <TabBar active="Clubs" />
    </Phone>
  );
}

/** Club page: next meeting, the race line, and the vote for what's next. */
export function ClubScene({ className }: { className?: string }) {
  const racers = [
    { name: "Ana Reyes", at: 81 },
    { name: "Priya Shah", at: 64 },
    { name: "Sam Lee", at: 54 },
    { name: "Leo Martins", at: 37 },
  ];
  return (
    <Phone
      className={className}
      label="A club page: the next meeting on Thursday at 7 PM with five people going, each member's place on a race line through the book, and the vote for the next pick."
    >
      <div className="flex flex-1 flex-col gap-2.5 overflow-hidden px-4 pt-2">
        <p className="font-display text-base font-semibold text-ink">Thursday Night Readers</p>
        <div className="flex gap-3 rounded-2xl border border-line bg-surface p-3">
          <span className="flex w-11 flex-col items-center rounded-lg bg-primary py-1 text-primary-ink">
            <span className="text-[9px] font-semibold uppercase">Dec</span>
            <span className="font-display text-lg leading-none font-semibold">18</span>
          </span>
          <div className="text-[10px] leading-snug">
            <p className="font-semibold text-ink">Thursday, 7 PM · Ana’s place</p>
            <p className="text-ink-muted">Up to chapter 14</p>
            <div className="mt-1 flex -space-x-1.5">
              {racers.map((r) => (
                <Avatar key={r.name} name={r.name} size="sm" className="size-5 text-[8px] ring-2 ring-bg" />
              ))}
              <span className="ml-2.5 self-center text-ink-muted">5 going</span>
            </div>
          </div>
        </div>
        <div className="flex flex-col gap-2 rounded-2xl border border-line bg-surface p-3">
          <p className="text-[10px] font-semibold text-ink">The Lantern Keeper · where everyone is</p>
          <div className="relative my-3 h-1.5 rounded-full bg-surface-sunken">
            <span className="absolute inset-y-0 left-0 rounded-full bg-aurora" style={{ width: "81%" }} />
            {racers.map((r) => (
              <span key={r.name} className="absolute top-1/2 -translate-x-1/2 -translate-y-1/2" style={{ left: `${r.at}%` }}>
                <Avatar name={r.name} size="sm" className="size-5 text-[8px] ring-2 ring-bg" />
              </span>
            ))}
          </div>
        </div>
        <div className="flex flex-col gap-2 rounded-2xl border border-line bg-surface p-3">
          <p className="text-[10px] font-semibold text-ink">Vote: next month’s book</p>
          {[
            { book: BOOKS.salt, pts: 14 },
            { book: BOOKS.pines, pts: 11 },
            { book: BOOKS.ember, pts: 6 },
          ].map((v, i) => (
            <div key={v.book.title} className="flex items-center gap-2 text-[10px]">
              <span className="w-3 font-semibold text-ink-faint">{i + 1}</span>
              <BookCover {...v.book} className="w-6" />
              <span className="flex-1 truncate text-ink">{v.book.title}</span>
              <span className="font-semibold text-ink-muted">{v.pts} pts</span>
            </div>
          ))}
        </div>
      </div>
      <TabBar active="Clubs" />
    </Phone>
  );
}

/** Stats: streak, yearly goal and achievement stamps. */
export function StatsScene({ className }: { className?: string }) {
  return (
    <Phone
      className={className}
      label="Your reading panel: a 12-day streak, 18 of 30 books toward the yearly goal, a row of covers read this year and achievement stamps."
    >
      <div className="flex flex-1 flex-col gap-2.5 overflow-hidden px-4 pt-2">
        <div className="flex items-center gap-3">
          <Avatar name="Sam Lee" size="lg" />
          <div>
            <p className="font-display text-base font-semibold text-ink">Sam Lee</p>
            <p className="text-[10px] text-ink-muted">Reading since March</p>
          </div>
        </div>
        <div className="grid grid-cols-3 gap-2 text-center">
          {[
            ["12", "day streak"],
            ["18", "books"],
            ["5,210", "pages"],
          ].map(([n, l]) => (
            <div key={l} className="rounded-xl border border-line bg-surface py-2">
              <p className="font-display text-base font-semibold text-ink">{n}</p>
              <p className="text-[9px] text-ink-muted">{l}</p>
            </div>
          ))}
        </div>
        <div className="flex flex-col gap-1.5 rounded-2xl border border-line bg-surface p-3">
          <p className="flex justify-between text-[10px]">
            <b className="text-ink">2026 goal</b>
            <span className="text-ink-muted">18 of 30 books</span>
          </p>
          <Bar value={60} />
          <div className="mt-1 flex gap-1">
            {Object.values(BOOKS).map((b) => (
              <BookCover key={b.title} {...b} className="w-7" />
            ))}
          </div>
        </div>
        <div className="flex flex-col gap-2 rounded-2xl border border-line bg-surface p-3">
          <p className="text-[10px] font-semibold text-ink">Achievements</p>
          <div className="flex justify-between">
            <AchievementStamp glyph="❦" tone="gold" size={40} />
            <AchievementStamp glyph="✦" tone="silver" size={40} />
            <AchievementStamp glyph="◎" tone="aurora" size={40} />
            <AchievementStamp glyph="¶" tone="bronze" size={40} />
            <AchievementStamp glyph="★" tone="locked" size={40} />
          </div>
        </div>
      </div>
      <TabBar active="Home" />
    </Phone>
  );
}

/** The native reader mid page-turn. Always drawn on a page, so it uses Paper colours. */
export function ReaderScene({ className }: { className?: string }) {
  return (
    <Phone
      className={className}
      screenClassName="[&]:bg-transparent"
      label="The iPhone reader: a page of a novel set in a serif face, with the corner curling back as the page turns."
    >
      <div data-theme="paper" className="absolute inset-0 flex flex-col bg-bg px-6 pt-12 pb-8 text-ink">
        <p className="text-center text-[9px] tracking-[0.2em] text-ink-faint uppercase">Chapter Fourteen</p>
        <p className="mt-1 text-center font-display text-lg font-semibold">The Weir</p>
        <div className="mt-4 flex flex-col gap-3 font-display text-[11px] leading-[1.65] text-ink">
          <p>
            <span className="float-left mr-1 font-display text-[2.4rem] leading-[0.8] font-semibold">T</span>he river
            had been loud all night, and by morning it had found the low road. Wren stood at the window with the lamp
            still burning, though the sky was light enough to read by.
          </p>
          <p>
            Her father’s letters were on the sill where she had left them, tied with the same blue thread. She did not
            open them. She knew how the last one ended.
          </p>
          <p>“We go at the turn of the tide,” she said, to no one, and the house agreed by creaking.</p>
        </div>
        <p className="mt-auto text-[9px] text-ink-faint">248 of 400 · 12 min left in chapter</p>
        {/* The page curl: the turned-back corner and the shadow it throws. */}
        <span
          className="absolute right-0 bottom-0 size-24"
          style={{
            background:
              "linear-gradient(135deg, transparent 49%, var(--line-strong) 50%, var(--surface-raised) 58%, var(--bg) 78%, var(--surface-sunken) 100%)",
            borderTopLeftRadius: "100% 10%",
            boxShadow: "-10px -10px 24px -12px rgb(0 0 0 / 0.35)",
          }}
        />
      </div>
    </Phone>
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

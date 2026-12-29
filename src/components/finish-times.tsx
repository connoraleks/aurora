import Link from "next/link";
import { BookCoverLink } from "@/components/book-links";
import { OpenWhenLinked } from "@/app/(app)/books/[bookId]/open-when-linked";
import { Avatar } from "@/components/ui/avatar";
import { SectionCard } from "@/components/ui/section-card";
import {
  CLUB_FINISH_NOTE,
  FINISH_TIMES_NOTE,
  QUICKEST_NOTE,
  SPEED_BOOKS,
  daysText,
  fastestFinish,
  formatText,
  overallSpeeds,
  pagesADay,
  pagesAnHour,
  quickDetail,
  readingLine,
  speedDetail,
  speedLabel,
  speedValue,
  type BookSpeed,
  type FinishTime,
  type QuickRead,
} from "@/domain/finish-times";
import { firstName } from "@/domain/words";
import { cn } from "@/lib/cn";

/**
 * Finish times (days, compared with friends and clubs on the same book) and reading speed (pages
 * an hour, only ever the reader's own). The same pieces as FinishTimesViews in the iPhone app.
 */

export function FlagIcon({ className }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={cn("size-5 shrink-0 text-accent", className)} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M6 21V4M6 5h12l-2.5 4L18 13H6" />
    </svg>
  );
}

/** "Only you", with a lock, beside anything about your speed. */
export function OnlyYou() {
  return (
    <span className="inline-flex shrink-0 items-center gap-1 text-xs whitespace-nowrap text-ink-faint">
      <svg aria-hidden viewBox="0 0 24 24" className="size-3.5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
        <path d="M7 11h10a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2zM8 11V8a4 4 0 0 1 8 0v3" />
      </svg>
      Only you
    </span>
  );
}

/** Who finished, by days. Ties share a place. */
function Places({ times, viewerId }: { times: FinishTime[]; viewerId: string | null }) {
  return (
    <ol className="flex flex-col divide-y divide-line">
      {times
        .filter((t) => t.days != null)
        .map((t) => {
          const you = t.user_id === viewerId;
          return (
            <li key={t.user_id} className="flex items-center gap-3 py-2.5">
              <span className={cn("w-5 shrink-0 text-center font-display font-semibold tabular-nums", t.place === 1 ? "text-accent" : "text-ink-muted")}>{t.place}</span>
              <Avatar name={t.display_name} src={t.avatar_url} className={cn(you && "ring-2 ring-accent")} />
              <span className="flex min-w-0 flex-1 flex-col">
                <Link href={`/people/${t.username}`} className="truncate text-sm font-semibold text-ink hover:text-accent">
                  {you ? "You" : t.display_name}
                </Link>
                {t.format && <span className="text-xs text-ink-muted">{formatText(t.format)}</span>}
              </span>
              <span className="shrink-0 font-display font-semibold whitespace-nowrap text-ink tabular-nums">{daysText(t.days!)}</span>
            </li>
          );
        })}
    </ol>
  );
}

/**
 * Finish times under "With your people": who finished this book in how many days, then who is
 * reading it now. Nothing until somebody besides you is in it.
 */
export function FinishTimes({ times, viewerId, open }: { times: FinishTime[]; viewerId: string | null; open: boolean }) {
  if (!times.some((t) => t.user_id !== viewerId)) return null;
  const reading = times.filter((t) => t.days == null && t.user_id !== viewerId);
  const ranked = times.some((t) => t.days != null);
  return (
    <details open={open} className="group/times border-t border-line pt-1" id="finish-times">
      <summary className="flex min-h-11 cursor-pointer list-none items-center gap-2.5 text-sm [&::-webkit-details-marker]:hidden">
        <FlagIcon />
        <span className="flex-1 font-semibold text-ink">Finish times</span>
        <svg aria-hidden viewBox="0 0 24 24" className="size-4 shrink-0 text-ink-faint transition-transform group-open/times:rotate-90 motion-reduce:transition-none" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="M9 6l6 6-6 6" />
        </svg>
      </summary>
      <OpenWhenLinked id="finish-times" />
      <div className="flex flex-col gap-2.5">
        {ranked && <Places times={times} viewerId={viewerId} />}
        {reading.length > 0 && (
          <ul className="flex flex-col gap-2 rounded-xl bg-accent-soft px-3 py-2.5">
            {reading.map((t) => (
              <li key={t.user_id} className="flex items-center gap-2.5 text-sm text-ink">
                <Avatar name={t.display_name} src={t.avatar_url} size="sm" />
                <span className="min-w-0">
                  <Link href={`/people/${t.username}`} className="font-semibold hover:text-accent">
                    {firstName(t.display_name)}
                  </Link>{" "}
                  {readingLine(t)}
                </span>
              </li>
            ))}
          </ul>
        )}
        <p className="text-xs text-ink-muted">{FINISH_TIMES_NOTE}</p>
      </div>
    </details>
  );
}

/** A club's finish times, once it has met. Nothing with fewer than two people to compare. */
export function ClubFinishTimes({ times, viewerId }: { times: FinishTime[]; viewerId: string }) {
  const fastest = fastestFinish(times, viewerId);
  if (!fastest) return null;
  return (
    <section className="glass flex flex-col gap-3 rounded-2xl p-card" aria-labelledby="club-finish">
      <div className="flex items-start gap-2.5">
        <FlagIcon className="mt-0.5" />
        <div>
          <h2 id="club-finish" className="font-display text-lg leading-tight font-semibold tracking-tight text-ink">
            {fastest.title}
          </h2>
          <p className="text-sm text-ink-muted">{fastest.detail}</p>
        </div>
      </div>
      <Places times={times} viewerId={viewerId} />
      <p className="text-xs text-ink-muted">{CLUB_FINISH_NOTE}</p>
    </section>
  );
}

/** Pages an hour on a book you finished, by eye and by ear when you did both. */
export function BookSpeedLines({ speeds }: { speeds: BookSpeed[] }) {
  if (speeds.length === 0) return null;
  return (
    <div className="flex items-start justify-between gap-3 border-t border-line pt-4">
      <ul className="flex min-w-0 flex-col gap-2.5">
        {speeds.map((s) => (
          <li key={String(s.listening)} className="flex flex-col gap-0.5">
            <p className="flex flex-wrap items-baseline gap-x-1.5">
              <SpeedNumber speed={s} />
              <span className="text-sm text-ink">{s.listening ? speedLabel(s) : speeds.length > 1 ? speedLabel(s) : "pages an hour"}</span>
            </p>
            <p className="text-xs text-ink-muted">{speedDetail(s)}</p>
          </li>
        ))}
      </ul>
      <OnlyYou />
    </div>
  );
}

function SpeedNumber({ speed, large = false }: { speed: BookSpeed; large?: boolean }) {
  return (
    <span className={cn("font-display leading-none font-semibold tracking-tight text-ink tabular-nums", large ? "text-4xl" : "text-2xl")}>
      {speed.estimated && <span className={large ? "text-lg" : "text-base"}>about </span>}
      {pagesAnHour(speed)}
    </span>
  );
}

/** "Your speed" on Stats: over all your books, then book by book. */
export function YourSpeed({ speeds }: { speeds: BookSpeed[] }) {
  const { reading, listening } = overallSpeeds(speeds);
  const top = [reading, listening].filter((s) => s != null);
  const most = Math.max(1, ...speeds.map(pagesAnHour));
  const groups = [
    { title: "By book, reading", rows: speeds.filter((s) => !s.listening).slice(0, SPEED_BOOKS) },
    { title: "By book, listening", rows: speeds.filter((s) => s.listening).slice(0, SPEED_BOOKS) },
  ].filter((g) => g.rows.length > 0);
  return (
    <SectionCard id="speed" title="Your speed" aside={<OnlyYou />} className="gap-4">
      {top.length === 0 ? (
        <p className="text-sm text-ink-muted">
          Read or listen in the iPhone app, use the reading timer, or log from an Audible screenshot that shows its speed. Your pages an hour show up here.
        </p>
      ) : (
        <>
          <div className="grid grid-cols-2 gap-4">
            {top.map((s) => (
              <p key={String(s.listening)} className="flex flex-col gap-1.5">
                <SpeedNumber speed={s} large />
                <span className="text-sm [text-wrap:balance] text-ink-muted">{speedLabel(s)}</span>
              </p>
            ))}
          </div>
          {groups.map((g) => (
            <div key={g.title} className="flex flex-col gap-1 border-t border-line pt-3">
              <h3 className="text-xs font-semibold text-ink-muted">{g.title}</h3>
              <ul className="flex flex-col divide-y divide-line">
                {g.rows.map((s) => (
                  <li key={s.book_id} className="flex flex-col gap-1.5 py-2.5">
                    <div className="flex items-baseline justify-between gap-3">
                      <Link href={`/books/${s.book_id}`} className="min-w-0 truncate text-sm font-medium text-ink hover:text-accent">
                        {s.title}
                      </Link>
                      <span className="shrink-0 font-display font-semibold text-ink tabular-nums">{speedValue(s)}</span>
                    </div>
                    <div aria-hidden className="h-1.5 overflow-hidden rounded-full bg-surface-sunken">
                      <div className="h-full rounded-full bg-accent" style={{ width: `${(pagesAnHour(s) / most) * 100}%` }} />
                    </div>
                    <p className="text-xs text-ink-muted">{speedDetail(s)}</p>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </>
      )}
    </SectionCard>
  );
}

/** "Quickest reads" on Stats: your own finished books by pages a day. */
export function QuickestReads({ reads }: { reads: QuickRead[] }) {
  if (reads.length === 0) return null;
  return (
    <SectionCard id="quickest" title="Quickest reads">
      <p className="text-sm text-ink-muted">{QUICKEST_NOTE}</p>
      <ol className="flex flex-col divide-y divide-line">
        {reads.map((r) => (
          <li key={r.book_id} className="flex items-center gap-3 py-2.5">
            <BookCoverLink book={{ id: r.book_id, title: r.title, authors: [], cover_url: r.cover_url }} className="w-8" />
            <div className="min-w-0 flex-1">
              <Link href={`/books/${r.book_id}`} className="block truncate text-sm font-semibold text-ink hover:text-accent">
                {r.title}
              </Link>
              <p className="text-xs text-ink-muted">{quickDetail(r)}</p>
            </div>
            <span className="shrink-0 font-display font-semibold whitespace-nowrap text-ink tabular-nums">{pagesADay(r)}</span>
          </li>
        ))}
      </ol>
    </SectionCard>
  );
}

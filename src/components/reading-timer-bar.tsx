"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useSyncExternalStore, useTransition } from "react";
import { discardTimerAction, pauseTimerAction, resumeTimerAction } from "@/app/(app)/books/timer-actions";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { TIMER_WORDS, timerClock, timerElapsedSeconds, type ReadingTimer } from "@/domain/reading-timer";

function subscribeSeconds(callback: () => void) {
  const id = window.setInterval(callback, 1000);
  return () => window.clearInterval(id);
}
// The current second (stable within it, as useSyncExternalStore needs); none on the server.
const nowSecond = () => Math.floor(Date.now() / 1000) * 1000;
const noSecond = () => null;

/** The clock, ticking once a second while it runs. Its own component so only it redraws. */
function Clock({ timer }: { timer: ReadingTimer }) {
  const now = useSyncExternalStore(subscribeSeconds, nowSecond, noSecond);
  // On the server (and before hydrating) a running clock shows nothing that could jump.
  const seconds = timer.pausedAt ? timerElapsedSeconds(timer) : now == null ? null : timerElapsedSeconds(timer, now);
  return (
    <span className="font-display text-xl leading-none font-semibold text-ink tabular-nums" aria-hidden>
      {seconds == null ? "–:––" : timerClock(seconds)}
    </span>
  );
}

/**
 * The reading timer across the top of every page while it runs or is paused (the iPhone app
 * shows the same as a bar above the tabs and on the Lock Screen). Stop pauses it and opens the
 * book's log form with the time filled in; saving the log ends the timer.
 */
export function ReadingTimerBar({ timer }: { timer: ReadingTimer & { bookId: string; title: string } }) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [discarding, setDiscarding] = useState(false);
  const paused = !!timer.pausedAt;

  function run(action: () => Promise<{ error?: string }>, then?: () => void) {
    setError(null);
    startTransition(async () => {
      const result = await action();
      if (result.error) setError(result.error);
      else then?.();
    });
  }

  return (
    <section
      aria-label="Reading timer"
      className="glass mb-5 flex flex-wrap items-center gap-x-4 gap-y-2 rounded-2xl border border-line px-4 py-3"
    >
      <div className="flex min-w-0 flex-1 items-center gap-3">
        <span aria-hidden className="grid size-9 shrink-0 place-items-center rounded-full bg-accent-soft text-accent">
          <svg viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
            <circle cx="12" cy="13" r="8" />
            <path d="M12 9v4l2.5 2.5M9.5 2h5" />
          </svg>
        </span>
        <div className="flex min-w-0 flex-col gap-1">
          <p className="flex items-baseline gap-2">
            <Clock timer={timer} />
            {paused && <span className="text-sm font-medium text-ink-muted">{TIMER_WORDS.paused}</span>}
          </p>
          <Link href={`/books/${timer.bookId}`} className="truncate text-sm text-ink-muted hover:text-ink">
            <span className="sr-only">{paused ? "Timer paused for " : "Timing "}</span>
            {timer.title}
          </Link>
        </div>
      </div>
      <div className="flex items-center gap-2">
        <Button
          size="sm"
          variant="secondary"
          disabled={pending}
          onClick={() => run(paused ? resumeTimerAction : pauseTimerAction, () => router.refresh())}
        >
          {paused ? TIMER_WORDS.resume : TIMER_WORDS.pause}
        </Button>
        <Button
          size="sm"
          disabled={pending}
          onClick={() =>
            run(paused ? async () => ({}) : pauseTimerAction, () => {
              router.push(`/books/${timer.bookId}#log`);
              router.refresh();
            })
          }
        >
          {TIMER_WORDS.stop}
        </Button>
        {/* A mark, as in the iPhone app: a third word left no room for the book's title on a phone. */}
        <button
          type="button"
          disabled={pending}
          onClick={() => setDiscarding(true)}
          aria-label={`${TIMER_WORDS.discard} timer`}
          title={`${TIMER_WORDS.discard} timer`}
          className="tap-target grid size-8 shrink-0 place-items-center rounded-full text-ink-muted transition-colors hover:bg-surface-sunken hover:text-ink"
        >
          <svg aria-hidden viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
            <path d="M3.5 5.5h13M8 5.5V3.75h4V5.5M5 5.5l.75 11h8.5l.75-11M8.4 8.75v4.75M11.6 8.75v4.75" />
          </svg>
        </button>
      </div>
      {discarding && (
        <AskFirst
          question="Discard this timer?"
          detail="The time you read isn't saved."
          confirmLabel={TIMER_WORDS.discard}
          danger
          action={() => run(discardTimerAction, () => router.refresh())}
          fields={{}}
          onCancel={() => setDiscarding(false)}
        />
      )}
      {error && <ErrorText className="w-full">{error}</ErrorText>}
    </section>
  );
}

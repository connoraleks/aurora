"use client";

import { usePathname, useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { markAchievementsSeenAction } from "@/app/(app)/achievement-actions";
import { ACHIEVEMENTS, newUnlocks, toUnlocks, tone, unlockTitle, type Unlock } from "@/domain/achievements";
import { countRose } from "@/domain/freshness";
import { soon } from "@/domain/soon";
import { browserClient } from "@/lib/supabase/lazy-client";
import { AchievementStamp } from "./achievement-stamp";
import { useFinishMomentPlaying } from "./finish-moment";
import { useBadges } from "./notification-badges";
import { Button } from "./ui/button";
import { useDialogFocus } from "./ui/use-dialog-focus";

// Moving between pages saves nothing, so it checks no more than this often.
const MIN_GAP_MS = 20_000;
// After a save: long enough for a few quick taps to be one check, too short to notice.
const AFTER_SAVE_MS = 250;

/**
 * Award anything newly reached and return what the reader hasn't seen yet. Asks the database
 * straight from the browser (as the notification badges do), not through a server action:
 * the browser runs server actions one at a time, so a check that was still running made the
 * reader's next save (logging progress, a rating) wait for it.
 */
async function syncAchievements(): Promise<Unlock[]> {
  const supabase = await browserClient();
  const timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
  const [unseen, catalog] = await Promise.all([
    supabase.rpc("sync_achievements", { p_tz: timeZone }),
    supabase.from("achievements").select("key, thresholds, yearly"),
  ]);
  if (unseen.error || !Array.isArray(unseen.data)) return [];
  return toUnlocks(unseen.data, (catalog.data ?? []) as { key: string; thresholds: number[]; yearly: boolean }[]);
}

/**
 * Awards achievements and stamps each new one on screen, moments after what earned it. Everything
 * you save on the website is a server action that draws the page again, layout included, so a new
 * `drawnAt` means "something may have been saved": one check covers cheers, logs, reviews, votes and
 * whatever comes next, with nothing to add at each button. Other people earn you achievements too
 * (a cheer, a reply), so it also checks when a notification arrives, when the browser tab comes
 * back, and now and then while moving around.
 *
 * Everything earned before achievements existed arrives at once on the first check and is
 * shown as one summary instead of a stamp each. The iPhone app's AchievementCenter mirrors this.
 */
export function AchievementUnlocks({ drawnAt }: { drawnAt: string }) {
  const pathname = usePathname();
  const router = useRouter();
  const { unread } = useBadges();
  const finishPlaying = useFinishMomentPlaying();
  const last = useRef(0);
  const lastUnread = useRef(unread);
  const [queue, setQueue] = useState<Unlock[]>([]);
  const [summary, setSummary] = useState<Unlock[] | null>(null);
  const [check] = useState(() => {
    const announced = new Set<string>();
    return soon(async () => {
      const found = newUnlocks(await syncAchievements(), announced);
      if (found.length === 0) return;
      const backfill = found.filter((u) => u.backfilled);
      if (backfill.length > 0) setSummary(backfill);
      setQueue((waiting) => [...waiting, ...found.filter((u) => !u.backfilled)]);
      // Your trophy case and Home's "Almost there" behind the card show it too.
      router.refresh();
    }, AFTER_SAVE_MS);
  });

  useEffect(() => {
    last.current = Date.now();
    check();
  }, [drawnAt, check]);

  useEffect(() => {
    const checkNowAndThen = () => {
      if (document.visibilityState !== "visible" || Date.now() - last.current < MIN_GAP_MS) return;
      last.current = Date.now();
      check();
    };
    checkNowAndThen();
    document.addEventListener("visibilitychange", checkNowAndThen);
    return () => document.removeEventListener("visibilitychange", checkNowAndThen);
  }, [pathname, check]);

  useEffect(() => {
    if (countRose(lastUnread.current, unread)) check();
    lastUnread.current = unread;
  }, [unread, check]);

  const finish = () => void markAchievementsSeenAction();

  const showing = !finishPlaying;
  const current = summary ? null : queue[0];
  const dialog = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, showing && Boolean(summary || current));
  if (!showing || (!summary && !current)) return null;

  const dismiss = () => {
    if (summary) {
      setSummary(null);
      if (queue.length === 0) finish();
      return;
    }
    const rest = queue.slice(1);
    setQueue(rest);
    if (rest.length === 0) finish();
  };

  return (
    <div
      ref={dialog}
      // One above the menus and panels (z-50): it can come up while one of them is open.
      className="fixed inset-0 z-60 flex animate-fade-in items-center justify-center bg-bg/70 p-6 backdrop-blur-sm"
      role="dialog"
      aria-modal="true"
      aria-labelledby="unlock-title"
      onKeyDown={(e) => e.key === "Escape" && dismiss()}
      // A click beside the card closes it, the same as its button (and as the iPhone app).
      onClick={(e) => e.target === e.currentTarget && dismiss()}
    >
      <div className="glass flex w-full max-w-sm animate-rise-in flex-col items-center gap-4 rounded-2xl px-6 py-8 text-center shadow-[var(--shadow-md)]">
        {summary ? (
          <>
            <div className="flex -space-x-4">
              {summary.slice(0, 3).map((u) => (
                <AchievementStamp
                  key={`${u.key}-${u.level}`}
                  glyph={ACHIEVEMENTS[u.key]?.glyph ?? "✦"}
                  tone={u.yearly ? "gold" : tone(u.level, u.levelCount)}
                  size={72}
                  className="animate-stamp-in"
                />
              ))}
            </div>
            <h2 id="unlock-title" className="font-display text-2xl font-semibold text-ink">
              You&apos;ve earned {new Set(summary.map((u) => u.key)).size} achievements
            </h2>
            <p className="text-sm text-ink-muted">
              Book Worms now has achievements, and your reading so far already counts. Find them on your profile.
            </p>
          </>
        ) : (
          current && (
            <>
              <AchievementStamp
                glyph={ACHIEVEMENTS[current.key]?.glyph ?? "✦"}
                tone={current.yearly ? "gold" : tone(current.level, current.levelCount)}
                size={128}
                className="animate-stamp-in"
              />
              <p className="text-xs font-semibold tracking-wide text-ink-muted uppercase">Achievement unlocked</p>
              <h2 id="unlock-title" className="font-display text-2xl font-semibold text-ink">
                {unlockTitle(current.key, current.level, current.levelCount, current.yearly)}
              </h2>
              <p className="text-sm text-ink-muted">{current.text}</p>
            </>
          )
        )}
        <Button onClick={dismiss} data-autofocus>
          {summary || queue.length <= 1 ? "Nice" : "Next"}
        </Button>
      </div>
    </div>
  );
}

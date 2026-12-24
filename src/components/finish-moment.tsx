"use client";

import { useEffect, useState, useSyncExternalStore, type CSSProperties } from "react";
import { createPortal } from "react-dom";
import { themeRoot } from "@/components/ui/theme-root";
import { FINISH_MOMENT_MS, confettiPieces, playsFinishMoment, stampDate, type FinishMoment } from "@/domain/finish-moment";

// How many moments are on screen (one at most in practice), for whatever waits its turn.
let playing = 0;
const waiting = new Set<() => void>();
function setPlaying(change: 1 | -1) {
  playing += change;
  waiting.forEach((tell) => tell());
}
function subscribePlaying(tell: () => void) {
  waiting.add(tell);
  return () => void waiting.delete(tell);
}

/** True while the finish moment plays: a new achievement waits for it instead of covering it. */
export function useFinishMomentPlaying(): boolean {
  return useSyncExternalStore(subscribePlaying, () => playing > 0, () => false);
}

/** The four confetti colors, from the theme. */
const TONES = ["bg-accent", "bg-primary", "bg-success", "bg-ink-muted"];

/** The stamp itself: two rings, FINISHED across the middle and the day under it, in the theme's accent. */
export function FinishStamp({ date, className }: { date: string; className?: string }) {
  return (
    <svg viewBox="0 0 200 200" className={className} aria-hidden>
      {/* A disc of the page's own color, so the ink reads over whatever is behind it. */}
      <circle cx="100" cy="100" r="97" className="fill-bg" fillOpacity="0.96" />
      <g className="text-accent" fill="none" stroke="currentColor">
        <circle cx="100" cy="100" r="91" strokeWidth="4" />
        <circle cx="100" cy="100" r="81" strokeWidth="1.5" />
        <path d="M38 82h124M38 122h124" strokeWidth="1.5" />
        {/* A small open book above the word. */}
        <path d="M100 50v18M100 50c-6-4-13-5-20-4v18c7-1 14 0 20 4M100 50c6-4 13-5 20-4v18c-7-1-14 0-20 4" strokeWidth="2" strokeLinejoin="round" strokeLinecap="round" />
      </g>
      <g className="fill-accent" textAnchor="middle" fontWeight="700">
        <text x="100" y="112" fontSize="27" textLength="118" lengthAdjust="spacingAndGlyphs">
          FINISHED
        </text>
        {date && (
          <text x="100" y="146" fontSize="13" letterSpacing="1.5">
            {date}
          </text>
        )}
      </g>
    </svg>
  );
}

/**
 * Plays the moment once each time `play.key` changes: the stamp presses onto the middle of the
 * screen (with confetti falling behind it for "confetti"), holds, and fades. Nothing can be
 * clicked or focused, and it never blocks the page. With reduced motion the stamp fades in
 * and out in place and there is no confetti. It is drawn on the page's body: a glass card
 * (backdrop blur) would otherwise hold a fixed layer inside itself, off-center and under the
 * top bar. Same as FinishMomentOverlay in the iPhone app.
 */
export function FinishMomentPlayer({ play, style, date, title }: { play: { key: number } | null; style: FinishMoment; date: string; title?: string }) {
  const [shown, setShown] = useState<number | null>(null);
  const key = play?.key ?? null;
  useEffect(() => {
    if (key === null || style === "none") return;
    let done = false;
    const finish = () => {
      if (!done) setPlaying(-1);
      done = true;
    };
    setPlaying(1);
    const start = setTimeout(() => setShown(key), 0);
    const end = setTimeout(() => {
      setShown((s) => (s === key ? null : s));
      finish();
    }, FINISH_MOMENT_MS[style] + 100);
    return () => {
      clearTimeout(start);
      clearTimeout(end);
      finish();
    };
  }, [key, style]);

  return (
    <>
      <p role="status" className="sr-only">
        {shown !== null ? (title ? `Finished ${title}.` : "Finished.") : ""}
      </p>
      {shown !== null && style !== "none" && createPortal(
        <div key={shown} aria-hidden className="pointer-events-none fixed inset-0 z-40 overflow-hidden" data-finish-moment={style}>
          {style === "confetti" &&
            confettiPieces().map((piece, i) => (
              <span
                key={i}
                className={`finish-confetti absolute top-0 rounded-[1px] ${TONES[piece.tone]}`}
                style={
                  {
                    left: `${piece.left}%`,
                    width: piece.size,
                    height: Math.round(piece.size * 1.6),
                    animationDelay: `${piece.delayMs}ms`,
                    animationDuration: `${piece.durationMs}ms`,
                    "--drift": `${piece.drift}px`,
                    "--turn": `${piece.turn}deg`,
                  } as CSSProperties
                }
              />
            ))}
          <div className="absolute inset-0 grid place-items-center">
            <FinishStamp date={date} className="finish-stamp size-44 drop-shadow-[var(--shadow-md)] sm:size-52" />
          </div>
        </div>,
        // The app's themed layer, so the confetti is in your colors.
        themeRoot(),
      )}
    </>
  );
}

/**
 * Watches your copy on a book's page: when it goes from not finished to finished today while
 * the page is open ("I finished it", logging to the end, switching to Read), the moment plays.
 */
export function FinishWatcher({
  status,
  finishedOn,
  today,
  issue,
  style,
  title,
}: {
  status: string;
  finishedOn: string | null;
  today: string;
  issue: boolean;
  style: FinishMoment;
  title: string;
}) {
  const [was, setWas] = useState(status);
  const [play, setPlay] = useState<{ key: number } | null>(null);
  // The status came back changed from a save: decide during this render (no effect needed).
  if (was !== status) {
    setWas(status);
    if (playsFinishMoment({ style, was, now: status, finishedOn, today, issue })) setPlay((p) => ({ key: (p?.key ?? 0) + 1 }));
  }
  return <FinishMomentPlayer play={play} style={style} date={stampDate(today)} title={title} />;
}

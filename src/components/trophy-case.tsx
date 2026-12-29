"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, useTransition } from "react";
import { pinAchievementAction } from "@/app/(app)/achievement-actions";
import { setKeepsakeAction } from "@/app/(app)/keepsake-actions";
import { CATEGORY_TITLES, type AchievementCategory, type AchievementView } from "@/domain/achievements";
import { dayKey, formatDay } from "@/domain/days";
import { KEEPSAKE_INFO, keepsakeFor, type Keepsake } from "@/domain/shelf-look";
import { formatCount } from "@/domain/words";
import { AchievementStamp } from "./achievement-stamp";
import { KeepsakeMark } from "./shelf-look";
import { Button } from "./ui/button";
import { Card, CardBody } from "./ui/card";
import { ProgressBar } from "./ui/progress";

const ORDER: AchievementCategory[] = ["milestones", "range", "social", "competition", "hidden"];

/** Everybody sees what a reader earned; what is still to earn shows only on your own. */
const shownTrophies = (views: AchievementView[], isMe: boolean) => (isMe ? views : views.filter((v) => v.earned));

/** Which achievement's details are open, and the stamp that opened them. */
function useTrophyDetail(listed: AchievementView[], opensOn: string | null = null) {
  const [selected, setSelected] = useState<string | null>(opensOn);
  // Closing the details puts keyboard focus back on the stamp that opened them.
  const opener = useRef<HTMLElement | null>(null);
  return {
    detail: listed.find((v) => v.key === selected) ?? null,
    select(key: string, from: HTMLElement) {
      opener.current = from;
      setSelected(key);
    },
    closeDetail() {
      setSelected(null);
      opener.current?.focus();
    },
  };
}

/**
 * A reader's achievements on their profile: three to show off up front, then every
 * achievement as a stamp with progress toward its next level. Tap one for details; on your
 * own profile you can pin it to the front.
 */
export function TrophyCase({
  views,
  front,
  isMe,
  firstName,
  timeZone,
  keepsakesOut = [],
}: {
  views: AchievementView[];
  /** The three shown up front (pinned first, then newest). */
  front: AchievementView[];
  isMe: boolean;
  firstName: string;
  /** The viewer's, for the day a stamp was earned. */
  timeZone: string;
  /** Your own profile: the keepsakes set out on your shelf now (a stamp's comes with it). */
  keepsakesOut?: readonly Keepsake[];
}) {
  const [open, setOpen] = useState(false);
  const earned = views.filter((v) => v.earned).length;
  const listed = shownTrophies(views, isMe);
  const { detail, select, closeDetail } = useTrophyDetail(listed);

  return (
    // id="achievements": Home's "Almost there" lands here.
    <section id="achievements" aria-labelledby="achievements-title" className="scroll-mt-24">
      <Card>
        <CardBody className="flex flex-col gap-5">
          <div className="flex items-baseline justify-between gap-3">
            <h2 id="achievements-title" className="font-display text-xl font-semibold tracking-tight">
              Achievements
            </h2>
            <span className="text-sm text-ink-faint">
              {earned} earned
            </span>
          </div>

          {front.length === 0 ? (
            <p className="text-sm text-ink-muted">
              {isMe ? "Log some reading to earn your first stamp." : `${firstName} hasn't earned any yet.`}
            </p>
          ) : (
            <ul className="grid grid-cols-3 gap-3">
              {front.map((v) => (
                <li key={v.key}>
                  <button
                    type="button"
                    onClick={(event) => select(v.key, event.currentTarget)}
                    className="flex w-full flex-col items-center gap-2 rounded-xl p-2 text-center transition-colors hover:bg-surface-sunken"
                  >
                    <AchievementStamp glyph={v.glyph} tone={v.tone} size={72} />
                    <span className="text-sm font-semibold text-ink">{v.name}</span>
                    {v.levelCount > 1 && <span className="text-xs text-ink-faint">Level {v.level} of {v.levelCount}</span>}
                  </button>
                </li>
              ))}
            </ul>
          )}

          {detail && <Detail view={detail} isMe={isMe} timeZone={timeZone} keepsakesOut={keepsakesOut} onClose={closeDetail} />}

          {listed.length > front.length && (
            <div className="flex flex-col gap-4">
              <Button variant="ghost" edge="start" size="sm" className="self-start" onClick={() => setOpen((o) => !o)} aria-expanded={open}>
                {open ? "Hide" : isMe ? "See all achievements" : "See all"}
              </Button>
              {open && <TrophyList views={listed} isMe={isMe} onSelect={select} />}
            </div>
          )}
        </CardBody>
      </Card>
    </section>
  );
}

/** A page of all of a reader's achievements, open on one of them when a link named it. */
export function TrophyRoom({
  views,
  opensOn,
  isMe,
  firstName,
  timeZone,
  keepsakesOut = [],
}: {
  views: AchievementView[];
  /** The achievement to show the details of first: the one tapped in the friends feed. */
  opensOn: string | null;
  isMe: boolean;
  firstName: string;
  timeZone: string;
  keepsakesOut?: readonly Keepsake[];
}) {
  const listed = shownTrophies(views, isMe);
  const { detail, select, closeDetail } = useTrophyDetail(listed, opensOn);
  return (
    <Card>
      <CardBody className="flex flex-col gap-5">
        {detail && <Detail view={detail} isMe={isMe} timeZone={timeZone} keepsakesOut={keepsakesOut} onClose={closeDetail} />}
        {listed.length === 0 ? (
          <p className="text-sm text-ink-muted">{firstName} hasn&apos;t earned any yet.</p>
        ) : (
          <TrophyList views={listed} isMe={isMe} onSelect={select} />
        )}
      </CardBody>
    </Card>
  );
}

/** Achievements by kind, each a row that opens its details. */
function TrophyList({ views, isMe, onSelect }: { views: AchievementView[]; isMe: boolean; onSelect: (key: string, from: HTMLElement) => void }) {
  return (
    <div className="flex flex-col gap-4">
      {ORDER.map((category) => {
        const items = views.filter((v) => v.category === category);
        if (items.length === 0) return null;
        return (
          <div key={category} className="flex flex-col gap-2">
            <h3 className="text-xs font-semibold tracking-wide text-ink-muted uppercase">{CATEGORY_TITLES[category]}</h3>
            <ul className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              {items.map((v) => (
                <li key={v.key}>
                  <button
                    type="button"
                    onClick={(event) => onSelect(v.key, event.currentTarget)}
                    className="flex w-full items-center gap-3 rounded-xl p-2 text-left transition-colors hover:bg-surface-sunken"
                  >
                    <AchievementStamp glyph={v.glyph} tone={v.tone} size={44} />
                    <span className="flex min-w-0 flex-1 flex-col gap-1">
                      <span className="text-sm font-semibold text-ink">
                        {v.name}
                        {v.levelCount > 1 && v.level > 0 && (
                          <span className="font-normal text-ink-faint"> · Level {v.level}</span>
                        )}
                      </span>
                      {v.next && isMe ? (
                        <>
                          <span className="truncate text-xs text-ink-muted">{v.next.goal}</span>
                          <ProgressBar value={v.next.fraction * 100} label={`${v.name} progress`} className="h-1" />
                        </>
                      ) : (
                        <span className="truncate text-xs text-ink-muted">{v.earnedText ?? v.next?.goal}</span>
                      )}
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          </div>
        );
      })}
    </div>
  );
}

function Detail({
  view,
  isMe,
  timeZone,
  keepsakesOut,
  onClose,
}: {
  view: AchievementView;
  isMe: boolean;
  timeZone: string;
  keepsakesOut: readonly Keepsake[];
  onClose: () => void;
}) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const keepsake = keepsakeFor(view.key);
  const out = !!keepsake && keepsakesOut.includes(keepsake);
  const panel = useRef<HTMLElement>(null);
  // A panel in the page, not a pop-up: focus moves to it so a screen reader reads it out,
  // and Escape or Close goes back to the stamp.
  useEffect(() => {
    panel.current?.focus();
  }, [view.key]);
  return (
    <section
      ref={panel}
      tabIndex={-1}
      aria-label={view.name}
      onKeyDown={(event) => event.key === "Escape" && onClose()}
      className="flex items-start gap-4 rounded-xl border border-line bg-surface-sunken p-4"
    >
      <AchievementStamp glyph={view.glyph} tone={view.tone} size={64} />
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <p className="font-display text-lg font-semibold text-ink">{view.name}</p>
        {view.earnedText && <p className="text-sm text-ink">{view.earnedText}</p>}
        {view.earnedAt && (
          <p className="text-xs text-ink-faint">
            Earned {formatDay(dayKey(view.earnedAt, timeZone), { month: "long", day: "numeric", year: "numeric" })}
          </p>
        )}
        {view.next && (
          <div className="flex flex-col gap-1 pt-1">
            <p className="text-sm text-ink-muted">
              {view.earned ? "Next: " : ""}
              {view.next.goal}
            </p>
            <ProgressBar value={view.next.fraction * 100} label={`${view.name} progress`} />
            <p className="text-xs text-ink-faint tabular-nums">
              {formatCount(Math.floor(view.next.value))} of {formatCount(view.next.target)}
            </p>
          </div>
        )}
        {keepsake && (
          // Stamps that come with a keepsake say so, and on your own profile set it out from here.
          <div className="mt-1 flex items-center gap-3 rounded-xl border border-line px-3 py-2">
            <KeepsakeMark keepsake={keepsake} className="w-8 flex-none" />
            <div className="flex min-w-0 flex-1 flex-col">
              <p className="text-sm text-ink">Comes with a keepsake: the {KEEPSAKE_INFO[keepsake].name.toLowerCase()}</p>
              <p className="text-xs text-ink-muted">
                {!isMe
                  ? "It can stand among the books on a bookcase."
                  : !view.earned
                    ? "Earn this stamp to set it out among your books."
                    : out
                      ? "It's on your shelf. Tap it there to move it."
                      : "Set it out among the books on your shelf."}
              </p>
            </div>
            {isMe && view.earned && (
              <Button
                size="sm"
                variant="secondary"
                aria-busy={pending}
                onClick={() =>
                  start(async () => {
                    const result = await setKeepsakeAction(keepsake, !out);
                    setError(result.error ?? null);
                    if (!result.error) router.refresh();
                  })
                }
              >
                {out ? "Put away" : "Set it out"}
              </Button>
            )}
          </div>
        )}
        {error && <p className="text-sm text-danger">{error}</p>}
        <div className="flex gap-2 pt-1">
          {isMe && view.earned && (
            <Button
              size="sm"
              variant="secondary"
              aria-busy={pending}
              onClick={() =>
                start(async () => {
                  const result = await pinAchievementAction(view.key, !view.pinned);
                  setError(result.error ?? null);
                })
              }
            >
              {view.pinned ? "Unpin" : "Pin to front"}
            </Button>
          )}
          <Button size="sm" variant="ghost" edge={isMe && view.earned ? undefined : "start"} onClick={onClose}>
            Close
          </Button>
        </div>
      </div>
    </section>
  );
}

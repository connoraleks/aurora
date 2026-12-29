"use client";

import { useActionState, useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore } from "react";
import { BookMenu } from "@/components/book-menu";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Flights } from "@/components/ui/flights";
import { RankList } from "@/components/ui/rank-list";
import {
  ballotOrder,
  CAN_CHANGE,
  firstPick,
  movedTo,
  nextPlace,
  trayTitle,
  unsentLine,
  VOTE_IN,
  votedLine,
  votingHelp,
  winnerWait,
} from "@/domain/book-vote";
import { cn } from "@/lib/cn";
import type { NominationRow } from "@/lib/data";
import { castBallotAction, type ActivityFormState } from "./actions";
import { Podium, VoteCover } from "./podium";

// An order that isn't sent yet, kept in this browser so that leaving the page doesn't lose it.
const listeners = new Set<() => void>();
const memory = new Map<string, string>();

function read(key: string): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return memory.get(key) ?? null;
  }
}

function keep(key: string, order: string[] | null) {
  try {
    if (order) localStorage.setItem(key, JSON.stringify(order));
    else localStorage.removeItem(key);
  } catch {
    // Storage is off in this browser: at least for as long as the page is open.
    if (order) memory.set(key, JSON.stringify(order));
    else memory.delete(key);
  }
  listeners.forEach((l) => l());
}

function useKept(key: string): string[] | null {
  const raw = useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => read(key),
    () => null,
  );
  if (!raw) return null;
  try {
    const order: unknown = JSON.parse(raw);
    return Array.isArray(order) ? order.filter((id) => typeof id === "string") : null;
  } catch {
    return null;
  }
}

type Voted = { count: number; members: number };

/**
 * Your vote while voting is open: tap the books in the order you want them, drag to arrange, and
 * once it's sent, see it. "Change my vote" opens the same ballot again. Books left out score
 * nothing. The iPhone's is ios/Aurora/Clubs/BallotViews.swift.
 */
export function Ballot({
  clubId,
  roundId,
  viewerId,
  nominations,
  initial,
  voted,
  isAdmin,
}: {
  clubId: string;
  roundId: string;
  viewerId: string;
  nominations: NominationRow[];
  /** The vote that was sent, if there is one. */
  initial: string[] | null;
  voted: Voted;
  isAdmin: boolean;
}) {
  const key = `bw.ballot.${roundId}.${viewerId}`;
  const kept = useKept(key);
  // The books can change under an open ballot (an admin goes back to nominations and returns).
  const byId = new Map(nominations.map((n) => [n.id, n]));
  const books = [...byId.keys()];
  const sent = ballotOrder(null, initial ?? [], books);
  const ranked = ballotOrder(kept, sent, books);
  const hasVoted = sent.length > 0;
  const unsent = kept !== null && ranked.join() !== sent.join();
  // Once it's the vote that was sent, there's nothing left to keep.
  useEffect(() => {
    if (kept && !unsent) keep(key, null);
  }, [key, kept, unsent]);

  const [changing, setChanging] = useState(false);
  const [state, action, pending] = useActionState<ActivityFormState, FormData>(async (before, form) => {
    const result = await castBallotAction(before, form);
    if (result.ok) setChanging(false);
    return result;
  }, {});
  // An order changed after voting and not saved opens the ballot again, on the page's next visit too.
  const view = hasVoted && !changing && !unsent ? "in" : "ballot";

  const [said, setSaid] = useState("");
  const box = useRef<HTMLDivElement>(null);
  const top = useRef<HTMLElement>(null);
  /** Where the keyboard goes once a tapped cover has left the place it was tapped in. */
  const focusNext = useRef<string | null>(null);
  useLayoutEffect(() => {
    if (focusNext.current) box.current?.querySelector<HTMLElement>(focusNext.current)?.focus({ preventScroll: true });
    focusNext.current = null;
  });
  // The other view starts from its top, and says what it is.
  const shown = useRef(view);
  useEffect(() => {
    if (shown.current === view) return;
    shown.current = view;
    top.current?.focus({ preventScroll: true });
    if (box.current && box.current.getBoundingClientRect().top < 0) box.current.scrollIntoView({ block: "start", behavior: "smooth" });
  }, [view]);

  const title = (id: string) => byId.get(id)!.book.title;
  const place = (order: string[], id: string) => {
    keep(key, order);
    setSaid(`${title(id)}, place ${order.indexOf(id) + 1}`);
  };
  const left = books.filter((id) => !ranked.includes(id));

  return (
    <div ref={box} className="scroll-mt-40 [overflow-anchor:none]">
      <Flights page={view}>
        {view === "in" ? (
          <VoteIn order={sent.map((id) => byId.get(id)!)} voted={voted} isAdmin={isAdmin} heading={top} onChange={() => setChanging(true)} />
        ) : (
          <form action={action} className="flex flex-col gap-5">
            <input type="hidden" name="clubId" value={clubId} />
            <input type="hidden" name="roundId" value={roundId} />
            <input type="hidden" name="ranking" value={JSON.stringify(ranked)} />
            <p data-enter ref={top as React.Ref<HTMLParagraphElement>} tabIndex={-1} className="text-sm text-pretty text-ink-muted">
              {votingHelp({ ranked: ranked.length, left: left.length, changing: hasVoted })}
            </p>
            <RankList
              label="Your order"
              items={ranked.map((id) => ({ id, title: title(id), content: <RankedBook nomination={byId.get(id)!} /> }))}
              next={left.length > 0 ? nextPlace(ranked.length) : null}
              onMove={(id, to) => place(movedTo(ranked, id, to), id)}
              onLeaveOut={(id) => {
                focusNext.current = `[data-add="${id}"]`;
                keep(key, ranked.filter((x) => x !== id));
                setSaid(`${title(id)} left out`);
              }}
            />
            {left.length > 0 && (
              <div className="flex flex-col gap-3">
                <h3 data-enter className="text-sm font-semibold text-ink-muted">
                  {trayTitle(ranked.length)}
                </h3>
                <ul className="grid grid-cols-[repeat(auto-fill,minmax(5rem,1fr))] gap-x-4 gap-y-5 sm:grid-cols-[repeat(auto-fill,7rem)]">
                  {left.map((id, i) => (
                    <TrayBook
                      key={id}
                      nomination={byId.get(id)!}
                      place={ranked.length + 1}
                      onAdd={() => {
                        const after = left[i + 1] ?? left[i - 1];
                        focusNext.current = after ? `[data-add="${after}"]` : "[type=submit]";
                        place([...ranked, id], id);
                      }}
                    />
                  ))}
                </ul>
              </div>
            )}

            {state.error && <Alert tone="danger">{state.error}</Alert>}
            <div data-enter className="flex flex-col gap-3">
              <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
                <Button type="submit" disabled={pending || ranked.length === 0 || (hasVoted && !unsent)} className="max-sm:w-full">
                  {pending ? "Saving…" : hasVoted ? "Save my new order" : "Cast my vote"}
                </Button>
                {hasVoted && (
                  <Button
                    variant="ghost"
                    disabled={pending}
                    className="max-sm:w-full"
                    onClick={() => {
                      keep(key, null);
                      setChanging(false);
                    }}
                  >
                    Keep my vote as it was
                  </Button>
                )}
              </div>
              <div className="flex flex-col gap-1 text-sm text-pretty text-ink-muted">
                {unsent && !pending && <p>{unsentLine(hasVoted)}</p>}
                {!hasVoted && (
                  <p>
                    {votedLine(voted.count, voted.members)} {CAN_CHANGE}
                  </p>
                )}
              </div>
            </div>
          </form>
        )}
      </Flights>
      <p className="sr-only" role="status">
        {said}
      </p>
    </div>
  );
}

/** A book in the order. It opens in a new tab, to read about it beside the ballot. */
function RankedBook({ nomination }: { nomination: NominationRow }) {
  const { book } = nomination;
  return (
    <a href={`/books/${book.id}`} target="_blank" rel="noreferrer" draggable={false} className="flex min-w-0 items-center gap-3 hover:text-accent">
      <VoteCover nomination={nomination} className="w-12" />
      <span data-enter className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="line-clamp-2 text-[15px] leading-snug font-semibold">{book.title}</span>
        <span className="truncate text-xs text-ink-muted">{book.authors.join(", ")}</span>
      </span>
      <span className="sr-only">(opens in a new tab)</span>
    </a>
  );
}

/** A book that isn't in the order: tap it and it's next. Hold it for its menu, as any cover. */
function TrayBook({ nomination, place, onAdd }: { nomination: NominationRow; place: number; onAdd: () => void }) {
  const { book } = nomination;
  return (
    <li data-block={`tray:${nomination.id}`} className="relative min-w-0">
      <BookMenu bookId={book.id} title={book.title} compact>
        <button
          type="button"
          data-add={nomination.id}
          onClick={onAdd}
          aria-label={`Put ${book.title} in place ${place}`}
          className="flex w-full flex-col gap-2 text-left transition-[scale] duration-150 active:scale-[0.96]"
        >
          <VoteCover nomination={nomination} className="w-full" />
          <span data-enter className="flex w-full min-w-0 flex-col gap-0.5">
            <span className="line-clamp-2 text-sm leading-snug font-semibold">{book.title}</span>
            <span className="truncate text-xs text-ink-muted">{book.authors.join(", ")}</span>
          </span>
        </button>
      </BookMenu>
    </li>
  );
}

/** Your vote, sent: your first three up front, the rest under them, and how many have voted. */
function VoteIn({
  order,
  voted,
  isAdmin,
  heading,
  onChange,
}: {
  order: NominationRow[];
  voted: Voted;
  isAdmin: boolean;
  heading: React.Ref<HTMLElement>;
  onChange: () => void;
}) {
  return (
    <div className="flex flex-col gap-6 pt-4">
      <div className="flex flex-col items-center gap-5 text-center">
        <div data-enter className="flex flex-col items-center gap-1">
          <span className="mb-1 grid size-11 place-items-center rounded-full bg-success-soft text-success">
            <svg aria-hidden viewBox="0 0 24 24" className="size-6" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round">
              <path data-draw pathLength={1} strokeDasharray={1} d="m5 12.5 4.5 4.5L19 7.5" />
            </svg>
          </span>
          <h3 ref={heading as React.Ref<HTMLHeadingElement>} tabIndex={-1} className="font-display text-2xl font-semibold tracking-tight">
            {VOTE_IN}
          </h3>
          <p className="text-[15px] text-pretty text-ink-muted">{firstPick(order[0].book.title)}</p>
        </div>
        <Podium order={order} />
        <Button data-enter variant="secondary" onClick={onChange}>
          Change my vote
        </Button>
      </div>
      <VotedCount voted={voted} isAdmin={isAdmin} />
    </div>
  );
}

/** A bar for each member is only drawn while they can be told apart. */
const BARS = 16;

/** How many have voted, never who. */
function VotedCount({ voted: { count, members }, isAdmin }: { voted: Voted; isAdmin: boolean }) {
  return (
    <div data-enter className="flex flex-col gap-3 border-t border-line pt-5">
      {members <= BARS && (
        <div aria-hidden className="flex gap-1.5">
          {Array.from({ length: members }, (_, i) => (
            <span key={i} className={cn("h-2 flex-1 rounded-full", i < count ? "bg-success" : "bg-surface-sunken")} />
          ))}
        </div>
      )}
      <div className="flex flex-col gap-0.5">
        <p className="text-[15px] font-semibold">{votedLine(count, members)}</p>
        <p className="text-sm text-pretty text-ink-muted">{winnerWait({ everyone: count >= members, isAdmin })}</p>
      </div>
    </div>
  );
}

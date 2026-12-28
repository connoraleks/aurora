"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import type { NominationRow } from "@/lib/data";
import { castBallotAction, type ActivityFormState } from "./actions";

/**
 * Rank the nominations, favourite first. Books left in "Not ranked" score nothing.
 * Uses buttons rather than drag and drop so it works the same with touch, mouse and keyboard.
 */
export function Ballot({
  clubId,
  roundId,
  nominations,
  initial,
}: {
  clubId: string;
  roundId: string;
  nominations: NominationRow[];
  initial: string[] | null;
}) {
  const known = new Set(nominations.map((n) => n.id));
  const [order, setRanked] = useState<string[]>(() => initial ?? nominations.map((n) => n.id));
  // The books can change under an open ballot (an admin goes back to nominations and returns).
  const ranked = order.filter((id) => known.has(id));
  const [state, action, pending] = useActionState<ActivityFormState, FormData>(castBallotAction, {});
  const byId = new Map(nominations.map((n) => [n.id, n]));
  const unranked = nominations.filter((n) => !ranked.includes(n.id));

  const move = (index: number, delta: number) => {
    const next = [...ranked];
    const [item] = next.splice(index, 1);
    next.splice(index + delta, 0, item);
    setRanked(next);
  };

  return (
    <form action={action} className="flex flex-col gap-4">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="roundId" value={roundId} />
      <input type="hidden" name="ranking" value={JSON.stringify(ranked)} />

      <ol className="flex flex-col gap-2" aria-label="Your ranking">
        {ranked.map((id, i) => {
          const n = byId.get(id)!;
          return (
            <li key={id} className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-md border border-line bg-surface p-2">
              <span className="w-6 text-center font-display text-lg font-semibold text-accent">{i + 1}</span>
              {/* A new tab: leaving this page would drop a ranking that isn't submitted yet. */}
              <a
                href={`/books/${n.book.id}`}
                target="_blank"
                rel="noreferrer"
                className="row-words flex items-center gap-3 hover:text-accent"
              >
                <BookCover title={n.book.title} authors={n.book.authors} src={n.book.cover_url} className="w-8" />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="line-clamp-2 text-sm font-medium">{n.book.title}</span>
                  <span className="truncate text-xs text-ink-muted">{n.book.authors.join(", ")}</span>
                </span>
                <span className="sr-only">(opens in a new tab)</span>
              </a>
              <span className="ml-auto flex">
                <Button size="sm" variant="ghost" disabled={i === 0} onClick={() => move(i, -1)} aria-label={`Move ${n.book.title} up`}>
                  ↑
                </Button>
                <Button
                  size="sm"
                  variant="ghost"
                  disabled={i === ranked.length - 1}
                  onClick={() => move(i, 1)}
                  aria-label={`Move ${n.book.title} down`}
                >
                  ↓
                </Button>
                <Button size="sm" variant="ghost" onClick={() => setRanked((l) => l.filter((x) => x !== id))} aria-label={`Don't rank ${n.book.title}`}>
                  ✕
                </Button>
              </span>
            </li>
          );
        })}
      </ol>

      {unranked.length > 0 && (
        <div className="flex flex-col gap-2">
          <span className="text-sm text-ink-muted">Not ranked</span>
          <ul className="flex flex-wrap gap-2">
            {unranked.map((n) => (
              <li key={n.id}>
                <Button size="sm" variant="secondary" onClick={() => setRanked((l) => [...l, n.id])}>
                  + {n.book.title}
                </Button>
              </li>
            ))}
          </ul>
        </div>
      )}

      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
      <div>
        <Button type="submit" disabled={pending || ranked.length === 0}>
          {pending ? "Saving…" : initial ? "Update my vote" : "Cast my vote"}
        </Button>
      </div>
    </form>
  );
}

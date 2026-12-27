"use client";

import { useActionState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  bringWishlistAction,
  nominateOverlapAction,
  nominateTopOverlapsAction,
  type WishlistFormState,
} from "./actions";

const selectClass =
  "h-10 w-full rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink hover:border-line-strong sm:w-auto";

export function BringWishlistForm({
  clubId,
  shelves,
  current,
  wantCount,
}: {
  clubId: string;
  shelves: { id: string; name: string; count: number }[];
  /** "want", a shelf id, or null when not sharing yet. */
  current: string | null;
  wantCount: number;
}) {
  const [state, action] = useActionState<WishlistFormState, FormData>(bringWishlistAction, {});
  return (
    <form action={action} className="flex flex-col gap-3">
      <input type="hidden" name="clubId" value={clubId} />
      <div className="flex flex-wrap items-center gap-2">
        <label className="sr-only" htmlFor="wishlist-source">
          List to bring
        </label>
        <select id="wishlist-source" name="source" defaultValue={current ?? "want"} className={selectClass}>
          <option value="want">Want to read ({wantCount})</option>
          {shelves.map((s) => (
            <option key={s.id} value={s.id}>
              {s.name} ({s.count})
            </option>
          ))}
        </select>
        <Button type="submit" size="sm" variant={current ? "secondary" : "primary"} className="shrink-0 whitespace-nowrap">
          {current ? "Switch list" : "Bring my wishlist"}
        </Button>
      </div>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
    </form>
  );
}

export function NominateOverlapButton({
  clubId,
  roundId,
  bookId,
  title,
  count,
  returns = false,
}: {
  clubId: string;
  roundId: string;
  bookId: string;
  title: string;
  count: number;
  /** Go back to the vote once it's in, from a page you came to for this. */
  returns?: boolean;
}) {
  const [state, action] = useActionState<WishlistFormState, FormData>(nominateOverlapAction, {});
  return (
    <form action={action} className="flex flex-col items-end gap-1">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="roundId" value={roundId} />
      <input type="hidden" name="bookId" value={bookId} />
      <input type="hidden" name="count" value={count} />
      {returns && <input type="hidden" name="returns" value="vote" />}
      <Button type="submit" size="sm" variant="secondary" aria-label={`Nominate ${title}`}>
        Nominate
      </Button>
      {state.error && <span className="text-xs text-danger">{state.error}</span>}
    </form>
  );
}

export function NominateTopForm({ clubId, hasOpenRound, available }: { clubId: string; hasOpenRound: boolean; available: number }) {
  const [state, action] = useActionState<WishlistFormState, FormData>(nominateTopOverlapsAction, {});
  const options = [3, 5, 8, 10].filter((n, i) => i === 0 || n <= Math.max(available, 3));
  return (
    <form action={action} className="flex flex-col gap-2">
      <input type="hidden" name="clubId" value={clubId} />
      <div className="flex flex-wrap items-center gap-2">
        <label className="text-sm text-ink-muted" htmlFor="overlap-count">
          {hasOpenRound ? "Add the top" : "Start a vote with the top"}
        </label>
        <select id="overlap-count" name="count" defaultValue={String(Math.min(5, Math.max(available, 3)))} className={selectClass}>
          {options.map((n) => (
            <option key={n} value={n}>
              {n}
            </option>
          ))}
        </select>
        <Button type="submit" size="sm">
          {hasOpenRound ? "Add to the vote" : "Start the vote"}
        </Button>
      </div>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && <Alert tone="success">{state.ok}</Alert>}
    </form>
  );
}

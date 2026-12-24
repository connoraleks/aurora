"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { Alert } from "@/components/ui/alert";
import { Button, ButtonLink } from "@/components/ui/button";
import {
  DEFAULT_HOME,
  HOME_CARD_HINTS,
  HOME_CARD_LABELS,
  isUsualHomeOrder,
  type HomeArrangement,
  type HomeCard,
} from "@/domain/home-arrangement";
import { moveBook } from "@/domain/profile-space";
import { cn } from "@/lib/cn";
import { saveHomeArrangementAction } from "../actions";

/** Home's cards in order: move one up or down, or switch it off. */
export function ArrangeHomeForm({ saved }: { saved: HomeArrangement }) {
  const router = useRouter();
  const [home, setHome] = useState<HomeArrangement>(saved);
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const hidden = (k: HomeCard) => home.hidden.includes(k);
  const toggle = (k: HomeCard) =>
    setHome({ ...home, hidden: hidden(k) ? home.hidden.filter((h) => h !== k) : [...home.hidden, k] });
  const move = (from: number, to: number) => setHome({ ...home, order: moveBook(home.order, from, to) });
  const usual = isUsualHomeOrder(home) && home.hidden.length === 0;

  function save() {
    start(async () => {
      const result = await saveHomeArrangementAction(home.order, home.hidden);
      if (result.error) setError(result.error);
      else router.push("/home");
    });
  }

  return (
    <div className="flex flex-col gap-5">
      <ol className="flex flex-col gap-1">
        {home.order.map((k, i) => (
          <li key={k} className="glass flex items-center gap-2 rounded-xl px-3 py-2">
            <span className="w-5 shrink-0 text-right text-sm font-semibold text-ink-muted tabular-nums">{i + 1}</span>
            <span className={cn("min-w-0 flex-1", hidden(k) && "opacity-60")}>
              <span className="block text-sm font-medium text-ink">{HOME_CARD_LABELS[k]}</span>
              <span className="block text-xs text-ink-muted">{hidden(k) ? "Hidden from Home" : HOME_CARD_HINTS[k]}</span>
            </span>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              disabled={i === 0}
              onClick={() => move(i, i - 1)}
              aria-label={`Move ${HOME_CARD_LABELS[k]} up`}
            >
              ↑
            </Button>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              disabled={i === home.order.length - 1}
              onClick={() => move(i, i + 1)}
              aria-label={`Move ${HOME_CARD_LABELS[k]} down`}
            >
              ↓
            </Button>
            <input
              type="checkbox"
              role="switch"
              checked={!hidden(k)}
              onChange={() => toggle(k)}
              aria-label={`Show ${HOME_CARD_LABELS[k]}`}
              // ml-2: as far from the down arrow as the two arrows are from each other.
              className="ml-2 size-5 shrink-0 accent-accent"
            />
          </li>
        ))}
      </ol>
      <p className="text-sm text-ink-muted">
        Your greeting stays at the top. The book you put first sits right under it, ahead of New for you and the getting-started card. A card with nothing to show, like
        Up next with an empty list, stays out of the way on its own.
      </p>
      {error && <Alert tone="danger">{error}</Alert>}
      <div className="flex flex-wrap items-center gap-2">
        <Button type="button" onClick={save} disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
        <ButtonLink href="/home" variant="secondary">
          Cancel
        </ButtonLink>
        <Button type="button" variant="ghost" disabled={usual || pending} onClick={() => setHome(DEFAULT_HOME)}>
          Back to the usual Home
        </Button>
      </div>
    </div>
  );
}

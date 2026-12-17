"use client";

import { useSyncExternalStore } from "react";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";

const KEY = "home.gettingStarted.dismissed";
const listeners = new Set<() => void>();

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/**
 * First-day steps on Home: add a book, join a club, add a friend, like the iPhone app's
 * card. Goes away once all three are done, or when dismissed (remembered on this device).
 */
export function GettingStarted({ hasBook, hasClub, hasFriend }: { hasBook: boolean; hasClub: boolean; hasFriend: boolean }) {
  // Hidden on the server and until the browser says it wasn't dismissed, so it never flashes.
  const dismissed = useSyncExternalStore(
    subscribe,
    () => localStorage.getItem(KEY) === "1",
    () => true,
  );
  if (dismissed || (hasBook && hasClub && hasFriend)) return null;

  function dismiss() {
    localStorage.setItem(KEY, "1");
    listeners.forEach((l) => l());
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Getting started</CardTitle>
        <button type="button" onClick={dismiss} aria-label="Hide getting started" className="rounded-full p-1 text-ink-faint hover:text-ink">
          <svg aria-hidden viewBox="0 0 16 16" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
            <path d="M4 4l8 8M12 4l-8 8" />
          </svg>
        </button>
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        <Step done={hasBook} title="Add a book you're reading" detail="Any format: paper, e-reader or audiobook." action="Add" href="/books/add" />
        <Step done={hasClub} title="Join or start a club" detail="Got an invite link? Open it to join." action="Clubs" href="/clubs" />
        <Step done={hasFriend} title="Add a friend" detail="Friends see what you're reading and can cheer you on." action="Find" href="/friends/people" />
      </CardBody>
    </Card>
  );
}

function Step({ done, title, detail, action, href }: { done: boolean; title: string; detail: string; action: string; href: string }) {
  return (
    <div className="flex items-center gap-3">
      <span
        aria-hidden
        className={
          done
            ? "flex size-6 shrink-0 items-center justify-center rounded-full bg-accent text-xs font-bold text-surface"
            : "size-6 shrink-0 rounded-full border-2 border-line-strong"
        }
      >
        {done ? "✓" : null}
      </span>
      <div className="min-w-0 flex-1">
        <p className={done ? "text-ink-muted line-through decoration-ink-faint" : "font-medium text-ink"}>
          <span className="sr-only">{done ? "Done: " : "To do: "}</span>
          {title}
        </p>
        {!done && <p className="text-sm text-ink-muted">{detail}</p>}
      </div>
      {!done && (
        <ButtonLink href={href} size="sm" variant="secondary">
          {action}
        </ButtonLink>
      )}
    </div>
  );
}

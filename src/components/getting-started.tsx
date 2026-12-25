"use client";

import { useRouter } from "next/navigation";
import { useEffect, useSyncExternalStore } from "react";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { CardCloseButton } from "@/components/ui/card-close";
import { GETTING_STARTED_COOKIE } from "@/domain/home-arrangement";

// Where the card's close used to be remembered. Still read, so a card closed before the
// cookie existed stays closed.
const KEY = "home.gettingStarted.dismissed";
const listeners = new Set<() => void>();

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

const hasCookie = () => document.cookie.split("; ").includes(`${GETTING_STARTED_COOKIE}=1`);

function remember() {
  document.cookie = `${GETTING_STARTED_COOKIE}=1; path=/; max-age=${60 * 60 * 24 * 400}; samesite=lax`;
}

/**
 * First-day steps on Home: add a book, make the app yours, join a club, add a friend, like the
 * iPhone app's card. Goes away once the book, club and friend are there (nobody has to pick a
 * theme to be done), or when closed (remembered on this device in a
 * cookie, so Home arrives knowing and can leave out the empty cards that repeat these steps
 * while it shows). `closed` is what the server read from that cookie.
 */
export function GettingStarted({
  hasBook,
  hasClub,
  hasFriend,
  isYours,
  closed,
}: {
  hasBook: boolean;
  hasClub: boolean;
  hasFriend: boolean;
  /** Has a theme, or opened the walkthrough on this device. */
  isYours: boolean;
  closed: boolean;
}) {
  const router = useRouter();
  const dismissed = useSyncExternalStore(
    subscribe,
    () => hasCookie() || localStorage.getItem(KEY) === "1",
    () => closed,
  );
  // Closed on this device before the cookie existed: write it, and let Home lay itself out again.
  useEffect(() => {
    if (!closed && dismissed && !hasCookie()) {
      remember();
      router.refresh();
    }
  }, [closed, dismissed, router]);
  if (dismissed || (hasBook && hasClub && hasFriend)) return null;

  function dismiss() {
    remember();
    listeners.forEach((l) => l());
    router.refresh();
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Getting started</CardTitle>
        <CardCloseButton label="Hide getting started" onClick={dismiss} />
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        <Step done={hasBook} title="Add a book you're reading" detail="Any format: paper, e-reader or audiobook." action="Add" href="/search?type=books" />
        <Step done={isYours} title="Make it yours" detail="Pick a theme and a bookcase." action="Choose" href="/make-it-yours" />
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
            ? "flex size-6 shrink-0 items-center justify-center rounded-full bg-accent text-xs font-bold text-accent-ink"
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

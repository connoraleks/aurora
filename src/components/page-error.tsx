"use client";

import { useEffect } from "react";
import { Button, ButtonLink } from "@/components/ui/button";
import { reportBrowserError } from "@/lib/report-error";

/** What Next.js hands an error page: the thrown value (its `digest` matches the server log) and a way to try again. */
export type PageErrorProps = { error: unknown; retry: () => void };

/**
 * Shown when a page fails to load or a save falls over (the database can't be reached, a
 * loader throws). It says so in the app's own words and look, and hands you Try again and a
 * way home, so a bad moment isn't a dead end. The number is the one in the server's log.
 */
export function PageError({ error, retry, home = "/home" }: PageErrorProps & { home?: string }) {
  useEffect(() => {
    console.error(error);
    reportBrowserError(error, { handled: true });
  }, [error]);
  const digest = typeof error === "object" && error !== null && "digest" in error && typeof error.digest === "string" ? error.digest : null;
  return (
    <div className="mx-auto flex w-full max-w-md flex-col items-center gap-5 px-5 py-16 text-center">
      <title>Something went wrong · Book Worms</title>
      <h1 className="font-display text-3xl font-semibold tracking-tight text-ink">This page didn&apos;t load</h1>
      <p className="text-sm text-ink-muted">
        Something went wrong on our side. Try again in a moment. If it keeps happening,{" "}
        <a href="/support" className="tap-target font-semibold text-accent underline underline-offset-2 hover:text-accent-hover">
          tell us
        </a>
        .
      </p>
      <div className="flex flex-wrap justify-center gap-2">
        <Button onClick={() => retry()}>Try again</Button>
        <ButtonLink href={home} variant="secondary">
          Go home
        </ButtonLink>
      </div>
      {digest && <p className="text-xs text-ink-faint">Error {digest}</p>}
    </div>
  );
}

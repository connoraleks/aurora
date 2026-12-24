"use client";

import { useEffect, useState } from "react";
import { webUpdateReady, type AppVersionInfo } from "@/domain/app-update";
import { Button } from "./ui/button";

/** The commit this tab's code was built from (next.config.ts; empty outside Vercel). */
const THIS_BUILD = process.env.AURORA_WEB_BUILD;
/** How often an open, visible tab looks for a newer site. */
const CHECK_EVERY_MS = 10 * 60_000;

/**
 * "Book Worms has been updated": a small bar over the page when the live site is newer than the
 * code this tab is running (a tab left open across a deploy), with a Reload button. Checks when
 * the tab comes back into view and every 10 minutes while it's showing. The iPhone app's version
 * of this is the Home card in ios/Aurora/App/AppUpdate.swift. Saves nothing in the browser:
 * "Not now" lasts until that tab reloads or the site updates again.
 */
export function UpdateReady() {
  const [live, setLive] = useState<string | null>(null);
  const [dismissed, setDismissed] = useState<string | null>(null);

  useEffect(() => {
    if (!THIS_BUILD) return;
    let last = Date.now();
    const check = async () => {
      if (document.visibilityState !== "visible") return;
      last = Date.now();
      try {
        const res = await fetch("/api/v1/app-version", { cache: "no-store" });
        if (res.ok) setLive(((await res.json()) as AppVersionInfo).web);
      } catch {
        // Offline or the site is mid-deploy: ask again next time.
      }
    };
    const onVisible = () => {
      // Coming back to a tab after a while is when a deploy has most likely happened.
      if (document.visibilityState === "visible" && Date.now() - last > 60_000) void check();
    };
    const timer = window.setInterval(check, CHECK_EVERY_MS);
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, []);

  if (!webUpdateReady(THIS_BUILD, live) || dismissed === live) return null;

  return (
    <div
      role="status"
      className="fixed inset-x-4 bottom-[calc(max(1rem,env(safe-area-inset-bottom))+5rem)] z-20 mx-auto flex max-w-md animate-rise-in flex-wrap items-center gap-x-3 gap-y-1 rounded-2xl border border-line bg-surface-raised py-2.5 pr-2.5 pl-4 shadow-md sm:bottom-6"
    >
      {/* Narrow phones: the words get their own line and the buttons sit under them on the right. */}
      <p className="min-w-0 basis-full text-sm text-ink min-[400px]:flex-1 min-[400px]:basis-0">
        <span className="font-semibold">Book Worms has been updated.</span>{" "}
        <span className="text-ink-muted">Reload to get the newest version.</span>
      </p>
      <div className="ml-auto flex items-center gap-1">
        <Button size="sm" variant="ghost" onClick={() => setDismissed(live)}>
          Not now
        </Button>
        <Button size="sm" onClick={() => window.location.reload()}>
          Reload
        </Button>
      </div>
    </div>
  );
}

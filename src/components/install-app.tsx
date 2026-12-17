"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import { Button } from "./ui/button";

/**
 * Installing bookworms.live on an Android home screen (the manifest is src/app/manifest.ts).
 * Chrome fires `beforeinstallprompt` once it's happy the site can be installed; we keep the
 * event so a button can show Chrome's own Install dialog. Other browsers never fire it, so the
 * button falls back to telling people where the menu item is.
 */
type InstallPrompt = Event & { prompt: () => Promise<void>; userChoice: Promise<{ outcome: "accepted" | "dismissed" }> };

let saved: InstallPrompt | null = null;
let installed = false;
const listeners = new Set<() => void>();
const notify = () => listeners.forEach((fn) => fn());

if (typeof window !== "undefined") {
  window.addEventListener("beforeinstallprompt", (event) => {
    // Our button asks instead of Chrome's mini bar, at a moment that makes sense.
    event.preventDefault();
    saved = event as InstallPrompt;
    notify();
  });
  window.addEventListener("appinstalled", () => {
    installed = true;
    saved = null;
    notify();
  });
}

function subscribe(fn: () => void) {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

/** "prompt" when Chrome's dialog is ready, "installed" once added (or opened from the icon), else "manual". */
function useInstallState(): "prompt" | "installed" | "manual" | "unknown" {
  return useSyncExternalStore(
    subscribe,
    () => {
      if (installed || window.matchMedia("(display-mode: standalone)").matches) return "installed";
      return saved ? "prompt" : "manual";
    },
    () => "unknown",
  );
}

export function InstallAppButton({ fallback, label = "Add to home screen" }: { fallback: string; label?: string }) {
  const state = useInstallState();
  if (state === "unknown") return null;
  if (state === "installed") return <p className="text-sm text-ink-muted">Book Worms is on your home screen.</p>;
  if (state === "manual") return <p className="text-sm text-ink-muted">{fallback}</p>;
  return (
    <Button
      variant="secondary"
      onClick={async () => {
        const event = saved;
        if (!event) return;
        await event.prompt();
        const { outcome } = await event.userChoice;
        // Chrome only lets a saved event be used once.
        saved = null;
        if (outcome === "accepted") installed = true;
        notify();
      }}
    >
      {label}
    </Button>
  );
}

const DISMISSED_KEY = "bookworms.installHint.dismissed";

/**
 * A slim card at the top of the signed-in pages on Android phones that aren't using the home
 * screen icon yet. "Not now" hides it on this device for good.
 */
export function InstallAppHint() {
  const state = useInstallState();
  const [show, setShow] = useState(false);
  useEffect(() => {
    const android = /Android/i.test(navigator.userAgent);
    let dismissed = false;
    try {
      dismissed = localStorage.getItem(DISMISSED_KEY) === "1";
    } catch {
      // Private mode: show it, and "Not now" lasts for this page.
    }
    // Reading the device after the first paint keeps server and browser HTML the same.
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setShow(android && !dismissed);
  }, []);
  if (!show || state === "installed" || state === "unknown") return null;

  function dismiss() {
    try {
      localStorage.setItem(DISMISSED_KEY, "1");
    } catch {}
    setShow(false);
  }

  return (
    <div role="region" aria-label="Add Book Worms to your home screen" className="glass mb-6 flex flex-wrap items-center gap-x-4 gap-y-2 rounded-2xl px-4 py-3">
      <p className="min-w-0 flex-1 basis-56 text-sm text-ink">
        <span className="font-semibold">Keep Book Worms on your home screen.</span>{" "}
        <span className="text-ink-muted">
          {state === "prompt" ? "It opens like an app, no store needed." : "In Chrome, open the ⋮ menu and tap Add to Home screen."}
        </span>
      </p>
      <div className="ml-auto flex items-center gap-1">
        <Button variant="ghost" size="sm" onClick={dismiss}>
          Not now
        </Button>
        {state === "prompt" && <InstallAppButton fallback="" label="Add" />}
      </div>
    </div>
  );
}

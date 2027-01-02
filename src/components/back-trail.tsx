"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useEffect, useSyncExternalStore } from "react";
import { arrive, pageBefore, pageLabel, visit, wayBack, type TrailPage } from "@/domain/back-trail";

/** This browser tab's trail (src/domain/back-trail.ts). Only on this device, gone with the tab. */
const KEY = "aurora-back-trail";
const listeners = new Set<() => void>();
let trail: TrailPage[] | null = null;

function read(): TrailPage[] {
  if (trail) return trail;
  try {
    const kept: unknown = JSON.parse(sessionStorage.getItem(KEY) ?? "[]");
    trail = Array.isArray(kept) ? (kept as TrailPage[]) : [];
  } catch {
    trail = [];
  }
  const load = performance.getEntriesByType("navigation")[0] as PerformanceNavigationTiming | undefined;
  // Going back or reloading, the browser still names the page you first came from.
  const from = load?.type === "navigate" ? address(document.referrer) : null;
  const landed = address(load?.name ?? "");
  if (landed) trail = arrive(trail, from, landed);
  return trail;
}

/** One of our own pages as the trail notes it, or null. */
function address(link: string): string | null {
  if (!link.startsWith(`${location.origin}/`)) return null;
  const url = new URL(link);
  return url.pathname + url.search;
}

function write(next: TrailPage[]) {
  trail = next;
  try {
    sessionStorage.setItem(KEY, JSON.stringify(next));
  } catch {
    // Storage off or full: the trail lasts until the page is reloaded.
  }
  listeners.forEach((listener) => listener());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/** Notes each page you open. Once, in the signed-in layout; `me` is your username. */
export function BackTrail({ me }: { me: string }) {
  const path = usePathname();
  const query = useSearchParams().toString();
  useEffect(() => {
    write(visit(read(), { path, url: query ? `${path}?${query}` : path }));
  }, [path, query]);
  // A page's name is on it while it's open, so it's taken down with the tap that leaves it.
  useEffect(() => {
    function onClick() {
      const now = read();
      const last = now.at(-1);
      if (last?.path !== path) return;
      const heading = document.querySelector("main h1");
      // A heading that holds more than the name (a chat's has a photo and a count) marks the name.
      const name = heading?.querySelector("[data-page-name]") ?? heading;
      const label = pageLabel(path, document.title, name?.textContent, me);
      if (label !== last.label) write([...now.slice(0, -1), { ...last, label }]);
    }
    document.addEventListener("click", onClick, true);
    return () => document.removeEventListener("click", onClick, true);
  }, [path, me]);
  return null;
}

/** Where back leads from this page: the page you came from, or `fixed` if you arrived straight here. */
export function useWayBack(fixed: { href: string; label: string }): { href: string; label: string } {
  const path = usePathname();
  // As text, so an unchanged answer is the same answer.
  const before = useSyncExternalStore(
    subscribe,
    () => JSON.stringify(pageBefore(read(), path)),
    () => "null",
  );
  return wayBack(JSON.parse(before) as TrailPage | null, fixed);
}

/** For a form that leaves its page once it has saved: tells the action where you came from. */
export function BackField({ href }: { href: string }) {
  return <input type="hidden" name="back" value={useWayBack({ href, label: "" }).href} />;
}
